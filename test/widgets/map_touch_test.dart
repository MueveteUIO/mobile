import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:muevete_uio/features/map/vector/map_touch.dart';

/// What reached the native map: the action, and where each finger is.
typedef _Told = ({int action, int touch, Map<int, Offset> fingers});

const _down = 0, _up = 1, _move = 2, _cancel = 3, _landed = 5, _left = 6;

/// The one of the fingers that landed or left, as Android packs it.
int _of(int index, int action) => index << 8 | action;

/// Fingers as Android gives them to Flutter: one event for each finger, all
/// with the number of the same touch.
class _Hand {
  _Hand(this.tester);

  final WidgetTester tester;
  final Map<int, (int, Offset)> _at = {};
  int _pointer = 0;
  int _touch = 0;

  /// The device Android's engine makes up from the number of the finger.
  int _device(int id) => id << 3 | 1;

  Duration get _time => Duration(milliseconds: 8 * _touch);

  Future<void> down(int id, Offset at) async {
    _touch++;
    _at[id] = (++_pointer, at);
    tester.binding.handlePointerEvent(
      PointerDownEvent(
        pointer: _pointer,
        device: _device(id),
        position: at,
        timeStamp: _time,
        embedderId: _touch,
      ),
    );
    await tester.pump();
  }

  Future<void> move(Map<int, Offset> to) async {
    _touch++;
    for (final id in _at.keys.toList()..sort()) {
      final (pointer, from) = _at[id]!;
      final at = to[id] ?? from;
      _at[id] = (pointer, at);
      tester.binding.handlePointerEvent(
        PointerMoveEvent(
          pointer: pointer,
          device: _device(id),
          position: at,
          delta: at - from,
          timeStamp: _time,
          platformData: 2 | _at.length << 8,
          embedderId: _touch,
        ),
      );
    }
    await tester.pump();
  }

  Future<void> up(int id) async {
    _touch++;
    final (pointer, at) = _at.remove(id)!;
    tester.binding.handlePointerEvent(
      PointerUpEvent(
        pointer: pointer,
        device: _device(id),
        position: at,
        timeStamp: _time,
        embedderId: _touch,
      ),
    );
    await tester.pump();
  }

  Future<void> cancel() async {
    _touch++;
    for (final id in _at.keys.toList()..sort()) {
      tester.binding.handlePointerEvent(
        PointerCancelEvent(
          pointer: _at[id]!.$1,
          device: _device(id),
          position: _at[id]!.$2,
          timeStamp: _time,
          embedderId: _touch,
        ),
      );
    }
    _at.clear();
    await tester.pump();
  }
}

void main() {
  late List<_Told> told;

  /// A native view of 400 by 300 with a sheet below it.
  Future<_Hand> open(WidgetTester tester) async {
    told = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (call) async {
        if (call.method == 'create') return 7;
        if (call.method == 'resize') {
          final size = call.arguments as Map<Object?, Object?>;
          return {'width': size['width'], 'height': size['height']};
        }
        if (call.method == 'touch') {
          final a = call.arguments as List<Object?>;
          final ids = [for (final p in a[5]! as List) (p as List).first as int];
          final at = [
            for (final c in a[6]! as List)
              Offset((c as List)[7] as double, c[8] as double),
          ];
          told.add((
            action: a[3]! as int,
            touch: a[15]! as int,
            fingers: {for (final (i, id) in ids.indexed) id: at[i]},
          ));
        }
        return null;
      },
    );
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 400,
            height: 500,
            child: Column(
              children: [
                SizedBox(height: 50),
                Expanded(
                  child: MapTouch(child: AndroidView(viewType: 'map')),
                ),
                SizedBox(
                  height: 150,
                  width: 400,
                  child: ColoredBox(color: Color(0xFFFFFFFF)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return _Hand(tester);
  }

  void onAndroid(String what, Future<void> Function(WidgetTester) body) =>
      testWidgets(
        what,
        body,
        variant: TargetPlatformVariant.only(TargetPlatform.android),
      );

  onAndroid('a finger lifted and put back keeps its place', (tester) async {
    final hand = await open(tester);
    await hand.down(0, const Offset(100, 150));
    await hand.down(1, const Offset(300, 250));
    await hand.move({0: const Offset(90, 150), 1: const Offset(310, 250)});
    await hand.up(0);
    await hand.down(0, const Offset(80, 140));
    await hand.move({0: const Offset(70, 130), 1: const Offset(320, 260)});
    await hand.up(1);
    await hand.up(0);

    expect(told.map((t) => t.action), [
      _down,
      _of(1, _landed),
      _move,
      _of(0, _left),
      _of(0, _landed),
      _move,
      _of(1, _left),
      _up,
    ]);
    // In Android's order, so that its own touch is not moved by the distance
    // between both fingers. The map starts 50 px down the screen.
    expect(told[5].fingers.keys, [0, 1]);
    expect(told[5].fingers, {
      0: const Offset(70, 80),
      1: const Offset(320, 210),
    });
    // Each one points to the touch it comes from.
    expect(told.map((t) => t.touch), [1, 2, 3, 4, 5, 6, 7, 8]);
  });

  onAndroid('the map moves with a finger resting on the sheet', (tester) async {
    final hand = await open(tester);
    await hand.down(0, const Offset(200, 150));
    await hand.down(1, const Offset(200, 420));
    await hand.move({0: const Offset(180, 150)});
    await hand.move({0: const Offset(160, 150)});
    await hand.up(1);
    await hand.up(0);

    expect(told.map((t) => t.action), [_down, _move, _move, _up]);
    expect(told[2].fingers, {0: const Offset(160, 100)});
  });

  onAndroid('a finger that comes from outside is not on the map', (
    tester,
  ) async {
    final hand = await open(tester);
    await hand.down(0, const Offset(200, 420));
    await hand.down(1, const Offset(200, 150));
    await hand.move({1: const Offset(180, 150)});
    await hand.up(0);
    await hand.move({1: const Offset(170, 150)});
    await hand.up(1);

    expect(told.map((t) => t.action), [_down, _move, _move, _up]);
    // The number Android gave it, the same all the way.
    expect(told.map((t) => t.fingers.keys.single), everyElement(1));
  });

  onAndroid('three fingers and a gesture the system takes away', (
    tester,
  ) async {
    final hand = await open(tester);
    await hand.down(0, const Offset(100, 100));
    await hand.down(1, const Offset(200, 100));
    await hand.down(2, const Offset(300, 100));
    await hand.move({1: const Offset(200, 120)});
    await hand.up(1);
    await hand.cancel();
    await hand.down(0, const Offset(50, 60));

    expect(told.map((t) => t.action), [
      _down,
      _of(1, _landed),
      _of(2, _landed),
      _move,
      _of(1, _left),
      _cancel,
      _down,
    ]);
    expect(told.last.fingers, {0: const Offset(50, 10)});
  });

  onAndroid('something over the map keeps its own touches', (tester) async {
    var taps = 0;
    final hand = await open(tester);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: [
            const MapTouch(child: AndroidView(viewType: 'map')),
            Positioned(
              left: 0,
              top: 0,
              child: GestureDetector(
                onTap: () => taps++,
                child: const ColoredBox(
                  color: Color(0xFF000000),
                  child: SizedBox.square(dimension: 48),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    told.clear();
    await hand.down(0, const Offset(20, 20));
    await hand.up(0);
    expect(taps, 1);
    expect(told, isEmpty);
  });

  testWidgets('a map drawn by Flutter gets its touches as always', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      MapTouch(
        child: GestureDetector(
          onTap: () => taps++,
          child: const ColoredBox(color: Color(0xFF000000)),
        ),
      ),
    );
    await tester.tapAt(const Offset(100, 100));
    expect(taps, 1);
  });

  test('every native map of the app goes through it', () {
    final maps = RegExp(r'(MapTouch\(\s*child: )?ml\.MapLibreMap\(');
    final bare = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final m in maps.allMatches(f.readAsStringSync()))
            if (m[1] == null) f.path,
    ];
    expect(bare, isEmpty);
  });
}
