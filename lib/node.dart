import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'wire.dart';
import 'store.dart';

class Node {
  final Identity identity;
  final Store store;
  Node(this.identity, this.store);
  late SecureServerSocket server;
  int get port => server.port;
  void Function() changed = () {};
  final nearby = <String, Peer>{};
  final online = <String>{}, syncing = <String>{}, probing = <String>{};
  final active = <String>{}, stopped = <String>{};
  final sending = <String, double>{};
  final transferred = <String, int>{};
  final _inbound = <Wire>{};
  final _jobs = <String, Wire>{};
  final addresses = <String>[];
  RawDatagramSocket? _udp;
  Timer? _timer;
  bool closed = false;
  bool visible = false;
  bool _refreshing = false;
  Future<void> start({int listen = portDefault, bool discover = true}) async {
    server = await SecureServerSocket.bind(
      InternetAddress.anyIPv4,
      listen,
      identity.context,
    );
    server.listen(_serve, onError: (_) {});
    if (!discover) return;
    visible = store.data['visible'] ?? false;
    await refresh();
    _timer = Timer.periodic(const Duration(seconds: 5), (_) => refresh());
  }

  Future<void> refresh() async {
    if (_refreshing || closed) return;
    _refreshing = true;
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      addresses
        ..clear()
        ..addAll(
          interfaces
              .expand((i) => i.addresses)
              .map((a) => a.address)
              .where(local),
        );
      if (visible) {
        _udp ??= await _listen();
        _udp!.send(
          utf8.encode('Trama1 $port ${identity.id}'),
          InternetAddress('255.255.255.255'),
          portDefault,
        );
      } else {
        _udp?.close();
        _udp = null;
        nearby.clear();
      }
    } catch (_) {
      _udp?.close();
      _udp = null;
    } finally {
      _refreshing = false;
    }
    for (final peer in store.peers.values.toList()) {
      unawaited(sync(peer));
    }
    changed();
  }

  Future<RawDatagramSocket> _listen() async {
    final udp = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      portDefault,
    );
    udp.broadcastEnabled = true;
    udp.listen((event) {
      if (event != RawSocketEvent.read || !visible) return;
      final packet = udp.receive();
      if (packet == null || packet.data.length > 100) return;
      final fields = utf8.decode(packet.data, allowMalformed: true).split(' ');
      if (fields.length != 3 ||
          fields.first != 'Trama1' ||
          fields.last == identity.id) {
        return;
      }
      final peer = store.peers[fields.last];
      if (peer?.host == packet.address.address ||
          nearby[fields.last]?.host == packet.address.address) {
        return;
      }
      _probe(packet.address.address, int.tryParse(fields[1]) ?? 0);
    }, onError: (_) {});
    return udp;
  }

  void _probe(String host, int port) {
    if (probing.length >= 6 || nearby.length >= 32 || !probing.add(host)) {
      return;
    }
    unawaited(
      probe(host, port, knock: false)
          .then<void>((_) {})
          .catchError((_) {})
          .whenComplete(() => probing.remove(host)),
    );
  }

  Future<Peer> probe(String host, int port, {bool knock = true}) async {
    return connect(host, port, (wire, peer, nonce) async {
      if (peer.id == identity.id || closed) throw const FormatException();
      await wire.send({'op': 'hello', if (knock) 'port': this.port});
      await wire.read();
      if (store.peers.containsKey(peer.id)) {
        final old = store.peers[peer.id]!;
        store.peers[peer.id] = Peer(peer.id, peer.public, old.name, host, port);
        store.save();
      } else if (knock || visible) {
        nearby[peer.id] = peer;
      }
      changed();
      return peer;
    });
  }

  void trust(Peer p) {
    store.peers[p.id] = p;
    nearby.remove(p.id);
    store.save();
    changed();
  }

  void revoke(String who) {
    store.peers.remove(who);
    online.remove(who);
    for (final m in store.messages.where((x) => x['from'] == who)) {
      pause(m);
    }
    store.save();
    changed();
  }

  Future<void> _serve(SecureSocket socket) async {
    if (closed ||
        _inbound.length >= 20 ||
        !local(socket.remoteAddress.address)) {
      socket.destroy();
      return;
    }
    final wire = Wire(socket);
    _inbound.add(wire);
    String? sendingKey;
    try {
      final nonce = randomId();
      await wire.send({
        'name': store.name,
        'public': identity.public,
        'nonce': nonce,
      });
      final req = await wire.read();
      if (req['op'] == 'hello') {
        if (visible && req['port'] is int) {
          _probe(socket.remoteAddress.address, req['port']);
        }
        await wire.send({'ok': true});
        return;
      }
      final peer = store.peers[req['id']];
      if (peer == null ||
          !await identity.verify(peer.public, nonce, req['signature']) ||
          !store.peers.containsKey(peer.id)) {
        return;
      }
      final who = peer.id;
      switch (req['op']) {
        case 'sync':
          final page = store.page(who, req['after']);
          await wire.send(page);
        case 'receipt':
          final m = store.authorized(who, req['message']);
          final state = req['state'];
          if (!['done', 'declined'].contains(state)) return;
          store.receipts['${m['id']}:$who'] = state;
          store.save();
          changed();
          await wire.send({'ok': true});
        case 'file':
          final m = store.authorized(who, req['message']);
          final Json f = (m['files'] as List).firstWhere(
            (f) => f['id'] == req['file'],
          );
          final int offset = req['offset'];
          if (offset < 0 ||
              offset > f['size'] ||
              store.status(m) == 'withdrawn') {
            return;
          }
          final file = store.blob(f['hash']);
          if (await file.length() != f['size']) return;
          await wire.send({'ok': true});
          sendingKey = "${m['id']}:$who";
          var sent = offset;
          await for (final bytes in file.openRead(offset)) {
            if (!store.peers.containsKey(who) ||
                store.status(m) == 'withdrawn' ||
                closed) {
              return;
            }
            socket.add(bytes);
            await socket.flush().timeout(timeout);
            sent += bytes.length;
            sending[sendingKey] = sent / max(1, f['size']);
            changed();
          }
      }
    } catch (_) {
      // Invalid input or disconnect. Never log payloads or paths.
    } finally {
      if (sendingKey != null) {
        sending.remove(sendingKey);
        changed();
      }
      _inbound.remove(wire);
      wire.close();
    }
  }

  Future<Json> request(
    Peer peer,
    Json params, {
    Future<void> Function(Wire)? consume,
  }) async {
    return connect(peer.host, peer.port, (wire, remote, nonce) async {
      if (!store.peers.containsKey(peer.id) || closed) {
        throw StateError('revoked');
      }
      await wire.send({
        ...params,
        'id': identity.id,
        'signature': await identity.sign(peer.id, nonce),
      });
      final response = await wire.read();
      if (consume != null && response['ok'] == true) await consume(wire);
      return response;
    }, pin: peer.id);
  }

  Future<void> sync(Peer peer) async {
    if (!syncing.add(peer.id)) return;
    try {
      for (int i = 0; i < 32; i++) {
        final page = await request(peer, {
          'op': 'sync',
          'after': store.cursors[peer.id] ?? 0,
        });
        if (!store.peers.containsKey(peer.id) || closed) return;
        store.merge(peer, page);
        if (page['items'].length < 8) break;
      }
      online.add(peer.id);
      for (final m in store.messages.toList()) {
        if (m['from'] != peer.id || !store.target(m)) continue;
        final k = store.key(m);
        final state = store.status(m);
        if (['done', 'declined'].contains(state) &&
            store.receipts[k] != state) {
          await request(peer, {
            'op': 'receipt',
            'message': m['id'],
            'state': state,
          });
          store.receipts[k] = state;
          store.save();
        }
      }
    } catch (_) {
      online.remove(peer.id);
    } finally {
      syncing.remove(peer.id);
      changed();
    }
  }

  void pause(Json m) {
    final k = store.key(m);
    if (active.contains(k)) {
      stopped.add(k);
      _jobs[k]?.close();
    }
  }

  void decline(Json m) {
    if (active.contains(store.key(m))) return;
    for (final f in m['files']) {
      final tmp = store.partial(m, f);
      if (tmp.existsSync()) tmp.deleteSync();
    }
    store.progress[store.key(m)] = 'declined';
    store.save();
    changed();
  }

  void withdraw(Json m) {
    if (!store.mine(m)) return;
    store.progress[store.key(m)] = 'withdrawn';
    store.save();
    changed();
  }

  Future<void> receive(Json m) async {
    final k = store.key(m);
    if (!store.target(m) || !active.add(k)) return;
    stopped.remove(k);
    store.progress[k] = 'paused';
    store.save();
    transferred[k] = 0;
    changed();
    try {
      int complete = 0;
      for (final Json file in m['files']) {
        if (stopped.contains(k)) throw StateError('pause');
        final dest = store.blob(file['hash']);
        final tmp = store.partial(m, file);
        final int size = file['size'];
        if (!await dest.exists() || await digest(dest) != file['hash']) {
          for (int attempt = 0; attempt < 3; attempt++) {
            if (stopped.contains(k)) throw StateError('pause');
            try {
              if (!await tmp.exists()) await tmp.create();
              var pos = await tmp.length();
              if (pos > size) {
                await tmp.writeAsBytes([]);
                pos = 0;
              }
              if (pos < size) {
                final peer = store.peers[m['from']]!;
                await request(
                  peer,
                  {
                    'op': 'file',
                    'message': m['id'],
                    'file': file['id'],
                    'offset': pos,
                  },
                  consume: (wire) async {
                    _jobs[k] = wire;
                    final handle = await tmp.open(mode: FileMode.append);
                    try {
                      while (pos < size) {
                        if (stopped.contains(k) || closed) {
                          throw StateError('pause');
                        }
                        final b = await wire.bytes(min(128 * 1024, size - pos));
                        await handle.writeFrom(b);
                        pos += b.length;
                        transferred[k] = complete + pos;
                        changed();
                      }
                    } finally {
                      await handle.close();
                      _jobs.remove(k);
                    }
                  },
                );
              }
              if (await digest(tmp) != file['hash']) {
                await tmp.delete();
                throw StateError('integrity');
              }
              if (stopped.contains(k)) throw StateError('pause');
              await tmp.rename(dest.path);
              break;
            } catch (_) {
              if (attempt == 2 || stopped.contains(k)) rethrow;
              await Future<void>.delayed(
                Duration(milliseconds: 400 * (attempt + 1)),
              );
            }
          }
        } else if (tmp.existsSync()) {
          tmp.deleteSync();
        }
        complete += size;
        transferred[k] = complete;
      }
      store.progress[k] = 'done';
    } catch (e) {
      store.progress[k] = stopped.contains(k)
          ? 'paused'
          : e is FileSystemException
          ? 'disk'
          : 'failed';
    } finally {
      active.remove(k);
      stopped.remove(k);
      store.save();
      changed();
    }
  }

  Future<void> close() async {
    closed = true;
    _timer?.cancel();
    _udp?.close();
    for (final wire in [..._inbound, ..._jobs.values]) {
      wire.close();
    }
    await server.close();
  }
}
