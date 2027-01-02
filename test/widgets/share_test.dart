import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:muevete_uio/core/platform/native_channel.dart';
import 'package:muevete_uio/core/platform/share_text.dart';
import 'package:muevete_uio/core/theme/app_tokens.dart';
import 'package:muevete_uio/features/routing/application/places.dart';
import 'package:muevete_uio/features/routing/application/route_query.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/presentation/widgets/route_picture.dart';

import '../fixtures/fixtures.dart';
import 'harness.dart';

final _query = RouteQuery(
  origin: Place.point(ccElRecreo, name: 'El Recreo'),
  destination: Place.point(epn, name: 'EPN'),
  departAt: monday(10),
);

/// Its size and the color of its last corner.
Future<(int, int, Color)> _look(Uint8List png) async {
  final image = (await (await ui.instantiateImageCodec(
    png,
  )).getNextFrame()).image;
  final last = (await image.toByteData())!.buffer.asUint8List();
  final [r, g, b, a] = last.sublist(last.length - 4);
  return (image.width, image.height, Color.fromARGB(a, r, g, b));
}

/// Pictures are made outside the clock of the tests.
Future<void> waitFor(WidgetTester tester, bool Function() done) async {
  for (var i = 0; i < 100 && !done(); i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump();
  }
  expect(done(), isTrue);
}

void main() {
  /// What reached the share sheet of the phone.
  ///
  /// [opens]: what an iPhone answers; Android says nothing.
  List<({String text, Uint8List? picture})> sheet(
    WidgetTester tester, {
    bool? opens,
  }) {
    final sent = <({String text, Uint8List? picture})>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      nativeChannel,
      (call) async {
        if (call.method == 'share') {
          final sending = call.arguments as Map;
          sent.add((
            text: sending['text'] as String,
            picture: sending['picture'] as Uint8List?,
          ));
        }
        return opens;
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

  testWidgets(
    'a route is shared from its page',
    (tester) async {
      final sent = sheet(tester);
      final c = await pumpApp(tester);
      await pushTo(tester, c, _query.location('/0'));
      await tester.tap(find.byTooltip('Compartir la ruta'));
      await waitFor(tester, () => sent.isNotEmpty);
      expect(
        sent.single.text,
        startsWith('Cómo llegar desde El Recreo a EPN\n'),
      );
      final (width, height, corner) = (await tester.runAsync(
        () => _look(sent.single.picture!),
      ))!;
      expect(width, 1080);
      expect(height, greaterThan(width));
      expect(corner, AppBrandColors.blue);
      expect(find.byType(SnackBar), findsNothing);
      await tearDownApp(tester);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('a walk is told, not drawn', (tester) async {
    final sent = sheet(tester);
    final c = await pumpApp(tester);
    final near = RouteQuery(
      origin: Place.point(ccElRecreo, name: 'El Recreo'),
      destination: Place.point(
        LatLng(ccElRecreo.latitude + 0.002, ccElRecreo.longitude),
        name: 'La esquina',
      ),
      departAt: monday(10),
    );
    await pushTo(tester, c, near.location('/0'));
    await tester.tap(find.byTooltip('Compartir la ruta'));
    await waitFor(tester, () => sent.isNotEmpty);
    expect(sent.single.text, isNot(contains('Cuesta')));
    expect(sent.single.picture, isNull);
    await tearDownApp(tester);
  });

  testWidgets('without its picture the route still goes', (tester) async {
    final sent = sheet(tester);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    await shareText(
      context,
      'Cómo llegar',
      picture: () async => throw StateError('no memory left'),
    );
    expect(tester.takeException(), isStateError);
    expect(sent.single, (text: 'Cómo llegar', picture: null));
  });

  testWidgets('the picture does not say where the rider is', (tester) async {
    final it = RaptorRoutePlanner(NetworkGraph.build(miniNetwork()))
        .planSync(origin: ccElRecreo, destination: epn, departAt: monday(10))
        .firstWhere((it) => !it.isWalkOnly);
    expect(it.legs.first.type, LegType.walk);
    expect(it.legs.last.type, LegType.walk);
    final drawn = RoutePicture.drawn(it);
    expect(drawn.first.type, LegType.ride);
    expect(drawn.last.type, LegType.ride);

    await loadBodyFont(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: SingleChildScrollView(
          child: RoutePicture(
            itinerary: it,
            from: Place.current(ccElRecreo),
            to: Place.point(epn, name: 'EPN'),
            now: monday(10),
            network: miniNetwork(),
          ),
        ),
      ),
    );
    expectNoLayoutErrors(tester);
    String said(Widget w) => w is RichText ? w.text.toPlainText() : '';
    final words = tester.allWidgets.map(said).join('\n');
    expect(words, contains('Cómo llegar a EPN'));
    expect(words, contains('Bájate en ${it.rides.last.to.name}'));
    expect(words, contains('© OpenStreetMap'));
    expect(words, isNot(contains('desde')));
    expect(words, isNot(contains('ubicación')));
  });

  testWidgets('erasing my data erases the last picture', (tester) async {
    final asked = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      nativeChannel,
      (call) async {
        asked.add(call.method);
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        nativeChannel,
        null,
      ),
    );
    final c = await pumpApp(tester);
    await goTo(tester, c, '/profile');
    final wipe = find.text('Borrar mis datos');
    await tester.scrollUntilVisible(
      wipe,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(wipe);
    await settle(tester);
    expect(asked, isNot(contains('forgetShared')));
    await tester.tap(find.text('Borrar'));
    await settle(tester);
    expect(asked, contains('forgetShared'));
    await tearDownApp(tester);
  });

  testWidgets('on the way, the arrival; once there, that you made it', (
    tester,
  ) async {
    final sent = sheet(tester);
    final c = await pumpApp(tester);
    await startTrip(tester, c, _query);
    await tester.tap(find.byTooltip('Compartir tu llegada'));
    await settle(tester);
    expect(sent.single.text, startsWith('Voy a EPN y llego a eso de las 10:'));
    // Who waits needs one line, not a poster.
    expect(sent.single.picture, isNull);

    for (var i = 0; i < 12; i++) {
      final done = find.byTooltip('Avisar que llegaste');
      if (done.evaluate().isNotEmpty) break;
      await tester.tap(find.byType(FilledButton).last);
      await settle(tester);
    }
    await tester.tap(find.byTooltip('Avisar que llegaste'));
    await settle(tester);
    expect(sent.last.text, 'Ya llegué a EPN.');
    await tearDownApp(tester);
  });

  testWidgets('without a share sheet the text is left copied', (tester) async {
    final sent = sheet(tester, opens: false);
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
    await waitFor(tester, () => copied != null);
    await settle(tester);
    expect(sent.single.picture, isNotNull);
    expect(copied, startsWith('Cómo llegar'));
    expect(find.text('Copiado. Pégalo donde quieras.'), findsOneWidget);
    await tearDownApp(tester);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
