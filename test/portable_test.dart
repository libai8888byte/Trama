import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:trama/node.dart';
import 'package:trama/store.dart';
import 'package:trama/wire.dart';

import '../portable/trama.dart' show Console;

void main() {
  test('Browser control requires local origin and token, round trips a photo through the shared node', () async {
    final root = await Directory.systemTemp.createTemp('portable-test-');
    final nodes = <Node>[];
    final http = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() async {
      http.close(force: true);
      for (final node in nodes) {
        await node.close();
      }
      await root.delete(recursive: true);
    });
    for (final alias in ['Mac', 'Android']) {
      final id = await Identity.load(await Identity.create());
      final node = Node(
        id,
        Store(Directory('${root.path}/$alias'), id.id, alias),
      );
      await node.start(listen: 0, discover: false);
      nodes.add(node);
    }
    final mac = nodes.first, phone = nodes.last;
    final jpg = File('test/fixtures/photo.jpg');
    final console = Console(
      mac,
      Directory('portable'),
      () async {},
      pick: (folder) async => [folder ? root.path : jpg.path],
    );
    await console.start();
    addTearDown(() => console.server.close(force: true));
    final origin = 'http://${console.host}';
    Future<Json> call(
      String op, {
      Json? args,
      bool authorized = true,
      bool sameOrigin = true,
    }) async {
      final req = await http.postUrl(Uri.parse('$origin/api'));
      final bytes = utf8.encode(jsonEncode({'op': op, ...?args}));
      req.headers.set('origin', sameOrigin ? origin : 'http://other.invalid');
      if (authorized) {
        req.headers.set('authorization', 'Bearer ${console.token}');
      }
      req.contentLength = bytes.length;
      req.add(bytes);
      final res = await req.close();
      final text = await utf8.decoder.bind(res).join();
      if (!authorized || !sameOrigin) {
        expect(res.statusCode, 403);
        return {};
      }
      expect(res.statusCode, 200);
      return jsonDecode(text);
    }

    await call('state', authorized: false);
    await call('state', sameOrigin: false);
    final p = await call('probe', args: {'ip': '127.0.0.1:${phone.port}'});
    phone.trust(await phone.probe('127.0.0.1', mac.port));
    await call('trust', args: p);
    await call('select');
    await call(
      'send',
      args: {
        'to': [phone.identity.id],
        'text': 'Hello',
      },
    );
    await phone.sync(phone.store.peers[mac.identity.id]!);
    final received = phone.store.messages.single;
    expect(received['body'], 'Hello');
    await phone.receive(received);
    expect(phone.store.status(received), 'done');
    final copy = await phone.store.publish(
      'Reply',
      [Source.file(jpg)],
      {mac.identity.id},
    );
    for (int i = 0; i < 20 && mac.store.messages.length < 2; i++) {
      await mac.sync(mac.store.peers[phone.identity.id]!);
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
    final key = mac.store.key(copy);
    await call('accept', args: {'id': key});
    for (int i = 0; i < 40 && mac.active.isNotEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect((await call('state'))['status'][key], 'done');
    await call('export', args: {'id': key});
    expect(await digest(File('${root.path}/photo.jpg')), await digest(jpg));
  });
}
