import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/core/platform/native_channel.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

final _query = RouteQuery(
  origin: Place.point(ccElRecreo, name: 'El Recreo'),
  destination: Place.point(epn, name: 'EPN'),
  departAt: monday(10),
);

void main() {
  /// What reached the share sheet of Android.
  List<String> sheet(WidgetTester tester) {
    final sent = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      nativeChannel,
      (call) async {
        if (call.method == 'share') {
          sent.add((call.arguments as Map)['text'] as String);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        nativeChannel,
        null,
      ),
    );
    return sent;
  }

  testWidgets('a route is shared from its page', (tester) async {
    final sent = sheet(tester);
    final c = await pumpApp(tester);
    await pushTo(tester, c, _query.location('/0'));
    await tester.tap(find.byTooltip('Compartir la ruta'));
    await settle(tester);
    expect(sent.single, startsWith('Cómo llegar desde El Recreo a EPN\n'));
    expect(find.byType(SnackBar), findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('on the way, the arrival; once there, that you made it', (
    tester,
  ) async {
    final sent = sheet(tester);
    final c = await pumpApp(tester);
    await pushTo(tester, c, _query.location('/0/trip'));
    await tester.tap(find.byTooltip('Compartir tu llegada'));
    await settle(tester);
    expect(sent.single, startsWith('Voy a EPN y llego a eso de las 10:'));

    for (var i = 0; i < 12; i++) {
      final done = find.byTooltip('Avisar que llegaste');
      if (done.evaluate().isNotEmpty) break;
      await tester.tap(find.byType(FilledButton).last);
      await settle(tester);
    }
    await tester.tap(find.byTooltip('Avisar que llegaste'));
    await settle(tester);
    expect(sent.last, 'Ya llegué a EPN.');
    await tearDownApp(tester);
  });

  testWidgets('without a share sheet the text is left copied', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final c = await pumpApp(tester);
    await pushTo(tester, c, _query.location('/0'));
    await tester.tap(find.byTooltip('Compartir la ruta'));
    await settle(tester);
    expect(copied, startsWith('Cómo llegar'));
    expect(find.text('Copiado. Pégalo donde quieras.'), findsOneWidget);
    await tearDownApp(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
