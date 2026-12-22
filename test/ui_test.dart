import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:trama/main.dart';
import 'package:trama/node.dart';
import 'package:trama/store.dart';
import 'package:trama/wire.dart';

void main() {
  late Directory root;
  late Identity identity;
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('trama-ui-');
    identity = await Identity.load(await Identity.create());
  });
  tearDownAll(() async {
    await root.delete(recursive: true);
  });
  for (final width in [360, 1180]) {
    testWidgets('Conversation, language and two recipients at $width', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 780);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final s = Store(Directory('${root.path}/$width'), identity.id, 'Casa');
      final node = Node(identity, s);
      await tester.pumpWidget(Trama(Future.value(node)));
      await tester.pumpAndSettle();
      expect(find.text('Tu chat de archivos'), findsOneWidget);
      if (width < 850) {
        await tester.tap(find.text('Vincular equipo'));
        await tester.pumpAndSettle();
        expect(find.text('Mis dispositivos'), findsOneWidget);
        await tester.tap(find.byTooltip('Chat'));
      }
      await tester.tap(find.text('EN'));
      await tester.pumpAndSettle();
      expect(find.text('Your file chat'), findsOneWidget);
      node.trust(Peer('a' * 64, '', 'Mac', '127.0.0.1', 1));
      node.trust(Peer('b' * 64, '', 'PC', '127.0.0.1', 2));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      for (final name in ['Mac', 'PC']) {
        await tester.tap(find.widgetWithText(FilterChip, name));
        await tester.pumpAndSettle();
      }
      await tester.enterText(
        find.widgetWithText(TextField, 'Write a note'),
        'hello',
      );
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(s.messages.single['to'].length, 2);
      expect(s.messages.single['body'], 'hello');
      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Search notes or files'),
        'xxx',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matches'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
