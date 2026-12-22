import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:trama/wire.dart';
import 'package:trama/node.dart';
import 'package:trama/store.dart';

void main() {
  late Directory root;
  final all = <Node>[];
  final identities = <String>[];
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('trama-testing-');
    for (final name in ['Mac', 'PC', 'Phone', 'Tablet']) {
      final secret = await Identity.create();
      identities.add(secret);
      final id = await Identity.load(secret);
      final node = Node(
        id,
        Store(Directory('${root.path}/$name'), id.id, name),
      );
      await node.start(listen: 0, discover: false);
      all.add(node);
    }
  });
  tearDownAll(() async {
    for (final n in all) {
      await n.close();
    }
    await root.delete(recursive: true);
  });
  Future<Peer> find(Node a, Node b) => a.probe(
    const String.fromEnvironment('TEST_IPV4', defaultValue: '127.0.0.1'),
    b.port,
  );
  Future<void> pair(Node a, Node b) async {
    final ab = await find(a, b), ba = await find(b, a);
    expect(
      compareCode(ab.id, a.identity.id),
      compareCode(ba.id, b.identity.id),
    );
    a.trust(ab);
    b.trust(ba);
  }

  test('Local address filter and export names', () {
    expect(local('8.8.8.8'), false);
    expect(local('example.org'), false);
    expect(local('172.20.2.3'), true);
    expect(safeName('../../bad').contains('/'), false);
    expect(safeName('CON.txt'), '_CON.txt');
  });
  test('PKCS12 key can be imported by the Linux runtime', () async {
    final viaBundle = await Identity.load(identities.first, pkcs12: true);
    expect(viaBundle.id, all.first.identity.id);
  });
  test('Identity survives reload', () async {
    expect((await Identity.load(identities.first)).id, all.first.identity.id);
  });
  test(
    'Unpaired reader is refused and a changed TLS endpoint is rejected',
    () async {
      final a = all.first, b = all[1], c = all[2];
      final peer = await find(a, b);
      a.trust(peer);
      await expectLater(
        a.request(peer, {'op': 'sync', 'after': 0}),
        throwsA(anything),
      );
      final fake = Peer(peer.id, peer.public, peer.name, peer.host, c.port);
      await expectLater(
        a.request(fake, {'op': 'sync', 'after': 0}),
        throwsA(isA<HandshakeException>()),
      );
    },
  );
  test('Four peers, two recipients, explicit accept, independent receipt and history', () async {
    final a = all[0], b = all[1], c = all[2], d = all[3];
    for (final other in all.skip(1)) {
      await pair(a, other);
    }
    final files = <Source>[];
    for (final name in ['photo.jpg', 'video.mp4', 'empty.bin']) {
      final file = File('${root.path}/$name');
      final fixture = File('test/fixtures/$name');
      if (await fixture.exists()) {
        await fixture.copy(file.path);
      } else {
        await file.create();
      }
      files.add(Source.file(file));
    }
    final m = await a.store.publish(
      'Fotos',
      files,
      {b.identity.id, c.identity.id},
      shared: true,
      dates: true,
    );
    await Future.wait(
      all.skip(1).map((n) => n.sync(n.store.peers[a.identity.id]!)),
    );
    for (final n in all.skip(1)) {
      expect(n.store.messages.single['body'], 'Fotos');
      expect(n.store.blob(m['files'][0]['hash']).existsSync(), isFalse);
    }
    await expectLater(
      d.request(d.store.peers[a.identity.id]!, {
        'op': 'file',
        'message': m['id'],
        'file': m['files'][0]['id'],
        'offset': 0,
      }),
      throwsA(anything),
    );
    await Future.wait([
      for (final n in [b, c]) n.receive(n.store.messages.single),
    ]);
    for (final n in [b, c]) {
      expect(n.store.status(m), 'done');
      for (final Json f in m['files']) {
        expect(await digest(n.store.blob(f['hash'])), f['hash']);
      }
      await n.sync(n.store.peers[a.identity.id]!);
      expect(a.store.receipts["${m['id']}:${n.identity.id}"], 'done');
    }
    final f = m['files'].first;
    final saved = await c.store.export(f, root);
    expect(saved.path, endsWith('photo (1).jpg'));
    expect(await digest(saved), f['hash']);
    expect(await saved.length(), greaterThan(0));
    await a.store.publish('privado', [], {b.identity.id});
    await d.sync(d.store.peers[a.identity.id]!);
    expect(d.store.messages.length, 1);
  });
  test(
    'Offline catch-up over 30 notes, reverse direction and no repeats',
    () async {
      final origin = all[3], receiver = all[2];
      await pair(origin, receiver);
      for (int i = 0; i < 36; i++) {
        await origin.store.publish('nota $i', [], {receiver.identity.id});
      }
      final before = receiver.store.messages.length;
      await receiver.sync(receiver.store.peers[origin.identity.id]!);
      await receiver.sync(receiver.store.peers[origin.identity.id]!);
      expect(receiver.store.messages.length, before + 36);
      expect(receiver.store.messages.last['body'], 'nota 35');
      await receiver.store.publish('respuesta', [], {origin.identity.id});
      await origin.sync(origin.store.peers[receiver.identity.id]!);
      expect(origin.store.messages.last['body'], 'respuesta');
    },
  );
  test(
    'Decline, sender withdrawal and resume retry on corrupt partial',
    () async {
      final a = all[1], b = all[3];
      await pair(a, b);
      final reader = b.store.peers[a.identity.id]!;
      final sample = Source('example.bin', () => Stream.value([1, 2, 3, 4, 5]));
      final m = await a.store.publish('', [sample], {b.identity.id});
      await b.sync(reader);
      final first = b.store.messages.last;
      b.decline(first);
      await b.sync(reader);
      expect(a.store.receipts["${m['id']}:${b.identity.id}"], 'declined');
      a.withdraw(m);
      await expectLater(
        b.request(reader, {
          'op': 'file',
          'message': m['id'],
          'file': m['files'].first['id'],
          'offset': 0,
        }),
        throwsA(anything),
      );
      await a.store.publish('ok', [sample], {b.identity.id});
      await b.sync(reader);
      final next = b.store.messages.last;
      final f = next['files'].first;
      await b.store.partial(next, f).writeAsBytes([0, 0]);
      await b.receive(next);
      expect(b.store.status(next), 'done');
      expect(await b.store.blob(f['hash']).readAsBytes(), [1, 2, 3, 4, 5]);
    },
  );
  test('Resume from disk, deduplicate and revoke access', () async {
    final a = all[0], b = all[1];
    await pair(a, b);
    final chunk = Uint8List(1024 * 1024);
    const count = int.fromEnvironment('MIB', defaultValue: 16);
    final src = Source(
      'data.bin',
      () => Stream.fromIterable(List.filled(count, chunk)),
    );
    final m = await a.store.publish('large', [src], {b.identity.id});
    final peer = b.store.peers[a.identity.id]!;
    await b.sync(peer);
    final incoming = b.store.messages.last;
    final f = m['files'].first;
    final key = b.store.key(incoming);
    b.changed = () {
      if ((b.transferred[key] ?? 0) >= 1024 * 1024) b.pause(incoming);
    };
    await b.receive(incoming);
    b.changed = () {};
    expect(b.store.status(incoming), 'paused');
    expect(
      await b.store.partial(incoming, f).length(),
      greaterThanOrEqualTo(1024 * 1024),
    );
    final restart = Store(b.store.dir, b.identity.id, 'PC');
    expect(restart.status(incoming), 'paused');
    await b.receive(incoming);
    expect(b.store.status(incoming), 'done');
    expect(await b.store.blob(f['hash']).length(), count * 1024 * 1024);
    final copy = await a.store.publish('again', [src], {b.identity.id});
    await b.sync(peer);
    a.revoke(b.identity.id);
    await b.receive(b.store.messages.last);
    expect(b.store.status(copy), 'done');
    await expectLater(
      b.request(peer, {'op': 'sync', 'after': 0}),
      throwsA(anything),
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
