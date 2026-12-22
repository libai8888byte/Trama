// Portable Mac front end. Only the TLS node is reachable from the LAN.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as path;

import 'package:trama/node.dart';
import 'package:trama/store.dart';
import 'package:trama/wire.dart';

typedef Picker = Future<List<String>> Function(bool folder);
Future<List<String>> choose(bool folder) async {
  // No user or network values enter the AppleScript source.
  const documents = '''
    set picked to choose file with multiple selections allowed
    set paths to {}
    repeat with f in picked
      set filename to POSIX path of f
      if filename contains (ASCII character 31) then error "Invalid path"
      set end of paths to filename
    end repeat
    set AppleScript's text item delimiters to ASCII character 31
    return paths as text
  ''';
  final result = await Process.run('/usr/bin/osascript', [
    '-e',
    folder ? 'return POSIX path of (choose folder)' : documents,
  ]);
  if (result.exitCode != 0) {
    if (result.stderr.toString().contains('-128')) return [];
    throw const FileSystemException();
  }
  return result.stdout
      .toString()
      .replaceFirst(RegExp(r'\r?\n$'), '')
      .split('\x1f');
}

class Console {
  final Node node;
  final Directory resources;
  final Picker pick;
  final Future<void> Function() stop;
  final token = randomId() + randomId();
  late final HttpServer server;
  final selected = <String, File>{};
  DateTime heartbeat = DateTime.now();
  bool preparing = false;
  bool cancel = false;
  Console(this.node, this.resources, this.stop, {this.pick = choose});
  Store get s => node.store;
  String get host => '127.0.0.1:${server.port}';
  String get url => 'http://$host/#$token';
  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen(handle);
  }

  Future<void> handle(HttpRequest r) async {
    final res = r.response;
    res.headers
      ..set('Cache-Control', 'no-store')
      ..set('Referrer-Policy', 'no-referrer')
      ..set('X-Content-Type-Options', 'nosniff')
      ..set(
        'Content-Security-Policy',
        "default-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'none'; object-src 'none'",
      );
    try {
      final route = r.uri.path;
      if (r.headers.value('host') != host) {
        res.statusCode = 403;
        return;
      }
      if (r.method == 'GET' &&
          const ['/', '/ui.js', '/ui.css'].contains(route)) {
        final name = route == '/' ? 'index.html' : route.substring(1);
        res.headers.contentType = ContentType(
          'text',
          route == '/'
              ? 'html'
              : route.endsWith('js')
              ? 'javascript'
              : 'css',
          charset: 'utf-8',
        );
        await res.addStream(File(path.join(resources.path, name)).openRead());
        return;
      }
      if (r.method != 'POST' ||
          route != '/api' ||
          r.headers.value('origin') != 'http://$host' ||
          r.headers.value('authorization') != 'Bearer $token' ||
          r.contentLength < 0 ||
          r.contentLength > 65536) {
        res.statusCode = 403;
        return;
      }
      final Json req = jsonDecode(await utf8.decoder.bind(r).join());
      final result = await action(req);
      res.headers.contentType = ContentType.json;
      res.write(jsonEncode(result));
    } catch (_) {
      res.statusCode = 400;
    } finally {
      try {
        await res.close();
      } catch (_) {}
    }
  }

  Json describe(Peer p) => {
    'id': p.id,
    'name': p.name,
    'host': p.host,
    'code': compareCode(s.self, p.id),
    'online': node.online.contains(p.id),
  };
  Future<Json> action(Json q) async {
    final op = q['op'];
    switch (op) {
      case 'settings':
        for (final k in ['es', 'shared', 'dates']) {
          if (q[k] is bool) s.data[k] = q[k];
        }
        s.save();
      case 'state':
        heartbeat = DateTime.now();
        return {
          'self': s.self,
          'name': s.name,
          'es': s.data['es'] ?? true,
          'shared': s.data['shared'] ?? false,
          'dates': s.data['dates'] ?? false,
          'visible': node.visible,
          'addresses': node.addresses,
          'nearby': node.nearby.values.map(describe).toList(),
          'peers': s.peers.values.map(describe).toList(),
          'messages': s.messages,
          'status': s.progress,
          'receipts': s.receipts,
          'active': node.active.toList(),
          'bytes': node.transferred,
          'sending': node.sending,
          'selected': selected.map(
            (k, v) => MapEntry(k, path.basename(v.path)),
          ),
          'busy': preparing,
        };
      case 'rename':
        final name = (q['name'] as String).trim();
        if (name.isEmpty || name.length > 36) throw const FormatException();
        s.data['name'] = name;
        s.save();
      case 'visible':
        node.visible = q['on'] == true;
        s.data['visible'] = node.visible;
        s.save();
        await node.refresh();
      case 'refresh':
        await node.refresh();
      case 'probe':
        final parts = (q['ip'] as String).trim().split(':');
        final peer = await node.probe(
          parts.first,
          parts.length == 1 ? portDefault : int.parse(parts.last),
        );
        if (!s.peers.containsKey(peer.id)) return describe(peer);
      case 'trust':
        final peer = node.nearby[q['id']]!;
        if (q['code'] != compareCode(s.self, peer.id)) {
          throw StateError('changed');
        }
        node.trust(peer);
        unawaited(node.sync(peer));
      case 'unlink':
        node.revoke(q['id']);
      case 'select':
        if (preparing) return {};
        final files = await pick(false);
        if (files.length + selected.length > 40) throw const FormatException();
        for (final f in files) {
          selected[randomId()] = File(f);
        }
      case 'remove':
        if (!preparing) selected.remove(q['id']);
      case 'cancel':
        cancel = true;
      case 'send':
        if (preparing) throw StateError('busy');
        preparing = true;
        cancel = false;
        final batch = Map.of(selected);
        try {
          await s.publish(
            q['text'],
            batch.values.map(Source.file).toList(),
            (q['to'] as List).cast<String>().toSet(),
            shared: q['shared'] == true,
            dates: q['dates'] == true,
            cancelled: () => cancel,
          );
          for (final id in batch.keys) {
            selected.remove(id);
          }
        } finally {
          preparing = false;
        }
      case 'accept' || 'decline' || 'pause' || 'withdraw' || 'export':
        final m = s.messages.cast<Json>().firstWhere(
          (m) => s.key(m) == q['id'],
        );
        switch (op) {
          case 'accept':
            if (s.target(m) && s.status(m) != 'done') {
              unawaited(node.receive(m));
            }
          case 'decline':
            if (s.target(m) && s.status(m) != 'done') node.decline(m);
          case 'pause':
            node.pause(m);
          case 'withdraw':
            node.withdraw(m);
          case 'export':
            if (!s.mine(m) && s.status(m) != 'done') {
              throw StateError('unavailable');
            }
            final dirs = await pick(true);
            if (dirs.isEmpty) return {};
            for (final Json f in m['files']) {
              await s.export(f, Directory(dirs.single));
            }
        }
      case 'clear':
        if (preparing || node.active.isNotEmpty) throw StateError('busy');
        s.clear();
      case 'quit':
        if (preparing || node.active.isNotEmpty || node.sending.isNotEmpty) {
          throw StateError('busy');
        }
        Timer(const Duration(milliseconds: 350), stop);
      default:
        throw const FormatException();
    }
    return {};
  }
}

Future<void> main(List<String> args) async {
  final smoke = args.contains('--test-local') && Platform.isLinux;
  if (!smoke && !Platform.isMacOS) throw UnsupportedError('macOS');
  final dir = Directory(
    path.join(
      Platform.environment['HOME']!,
      'Library',
      'Application Support',
      'Trama Portable',
    ),
  );
  await dir.create(recursive: true);
  final key = File(path.join(dir.path, '.identity'));
  if (!await key.exists()) {
    final generated = await Identity.create();
    await key.create(exclusive: true);
    await key.writeAsString(generated, flush: true);
  }
  final id = await Identity.load(await key.readAsString());
  final store = Store(dir, id.id, 'Mac · ${id.id.substring(0, 4)}');
  final node = Node(id, store);
  await node.start();
  late Console console;
  console = Console(node, Directory.current, () async {
    await console.server.close(force: true);
    await node.close();
    exit(0);
  });
  await console.start();
  Timer.periodic(const Duration(minutes: 1), (timer) {
    if (DateTime.now().difference(console.heartbeat).inMinutes >= 5 &&
        !console.preparing &&
        node.active.isEmpty &&
        node.sending.isEmpty) {
      timer.cancel();
      unawaited(console.stop());
    }
  });
  if (smoke) {
    stdout.writeln(console.url);
  } else {
    final open = await Process.run('/usr/bin/open', [console.url]);
    if (open.exitCode != 0) exit(1);
  }
}
