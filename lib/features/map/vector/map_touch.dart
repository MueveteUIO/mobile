import 'dart:async';
import 'dart:collection';

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Gives the native map of Android its fingers in the order Android has them.
///
/// Flutter lists the fingers of a native view in the order they arrived, and
/// Android by their number. They differ as soon as someone lifts the first
/// finger of a pinch and puts it back: Flutter then moves the whole gesture by
/// the distance between both fingers, and the map jumps from one place to
/// another. Flutter also stops telling the map anything while a second finger
/// rests outside it, on the sheet for example.
///
/// Wraps any map: one that Flutter itself draws gets its touches as always.
class MapTouch extends SingleChildRenderObjectWidget {
  const MapTouch({required Widget super.child, super.key});

  @override
  RenderMapTouch createRenderObject(BuildContext context) => RenderMapTouch();
}

class RenderMapTouch extends RenderProxyBox {
  late final _MapGesture _gesture = _MapGesture(_onEvent);
  final MapFingers _fingers = MapFingers();
  RenderAndroidView? _native;

  /// The native view below, if there is one.
  RenderAndroidView? get _view {
    final known = _native;
    if (known != null && known.attached) return known;
    RenderAndroidView? found;
    void look(RenderObject o) {
      if (found != null) return;
      if (o is RenderAndroidView) {
        found = o;
      } else {
        o.visitChildren(look);
      }
    }

    visitChildren(look);
    return _native = found;
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (_view == null) return super.hitTest(result, position: position);
    if (!size.contains(position)) return false;
    // The view below would hand the same fingers over in the other order.
    result.add(BoxHitTestEntry(this, position));
    return true;
  }

  @override
  void handleEvent(PointerEvent event, HitTestEntry entry) {
    if (event is PointerDownEvent && _view != null) _gesture.addPointer(event);
  }

  void _onEvent(PointerEvent event) {
    final view = _view;
    if (view == null) return;
    _fingers.add(event, view.globalToLocal(event.position), _send);
  }

  void _send(AndroidMotionEvent event) {
    final view = _view;
    if (view == null || !view.controller.isCreated) return;
    unawaited(view.controller.sendMotionEvent(event));
  }

  @override
  void dispose() {
    _gesture.dispose();
    super.dispose();
  }
}

/// Puts back together the touches that Flutter splits by finger.
class MapFingers {
  /// Bits that `AndroidTouchProcessor` adds to the number of the finger to say
  /// what is touching, before giving it to Flutter as the device.
  static const _toolBits = 3;

  /// Fingers on the map by Android's number: also the order Android has them.
  final SplayTreeMap<int, _Finger> _down = SplayTreeMap();

  int _downTime = 0;

  /// Moves told by Flutter that the map does not know about yet.
  PointerEvent? _moved;
  void Function(AndroidMotionEvent event)? _tell;

  /// Takes one touch, [at] a point of the map, and calls [send] with what the
  /// map has to know: right away when a finger lands or leaves, and once all
  /// the fingers have been told when they move.
  void add(
    PointerEvent event,
    Offset at,
    void Function(AndroidMotionEvent event) send,
  ) {
    final id = event.device >> _toolBits;
    // The rest of the fingers of the same touch come right after this one.
    if (_moved != null && _moved!.embedderId != event.embedderId) _tellMoves();
    switch (event) {
      case PointerDownEvent():
        _moved = null;
        if (_down.isEmpty) _downTime = event.timeStamp.inMilliseconds;
        _down[id] = _Finger(event, at);
        send(_motion(event, _action(id, AndroidViewController.kActionDown)));
      case PointerUpEvent():
        if (!_down.containsKey(id)) return;
        _moved = null;
        _down[id] = _Finger(event, at);
        send(_motion(event, _action(id, AndroidViewController.kActionUp)));
        _down.remove(id);
      case PointerMoveEvent():
        if (!_down.containsKey(id)) return;
        _down[id] = _Finger(event, at);
        _tell = send;
        if (_moved == null) scheduleMicrotask(_tellMoves);
        _moved = event;
      case PointerCancelEvent():
        // Android cancels the whole gesture at once.
        if (!_down.containsKey(id)) return;
        _moved = null;
        send(_motion(event, AndroidViewController.kActionCancel));
        _down.clear();
    }
  }

  void _tellMoves() {
    final event = _moved;
    _moved = null;
    if (event == null || _down.isEmpty) return;
    _tell?.call(_motion(event, AndroidViewController.kActionMove));
  }

  /// The first finger to land and the last to leave have an action of their
  /// own; the others say which one of them it was.
  int _action(int id, int alone) => _down.length == 1
      ? alone
      : AndroidViewController.pointerAction(
          _down.keys.toList().indexOf(id),
          alone == AndroidViewController.kActionDown
              ? AndroidViewController.kActionPointerDown
              : AndroidViewController.kActionPointerUp,
        );

  AndroidMotionEvent _motion(PointerEvent event, int action) =>
      AndroidMotionEvent(
        downTime: _downTime,
        eventTime: event.timeStamp.inMilliseconds,
        action: action,
        pointerCount: _down.length,
        pointerProperties: [
          for (final MapEntry(key: id, value: finger) in _down.entries)
            finger.properties(id),
        ],
        pointerCoords: [for (final finger in _down.values) finger.coords],
        metaState: 0,
        buttonState: 0,
        xPrecision: 1,
        yPrecision: 1,
        deviceId: 0,
        edgeFlags: 0,
        source: switch (event.kind) {
          PointerDeviceKind.mouse =>
            AndroidViewController.kInputDeviceSourceMouse,
          PointerDeviceKind.stylus || PointerDeviceKind.invertedStylus =>
            AndroidViewController.kInputDeviceSourceStylus,
          _ => AndroidViewController.kInputDeviceSourceTouchScreen,
        },
        flags: 0,
        motionEventId: event.embedderId,
      );
}

class _Finger {
  const _Finger(this.event, this.at);

  final PointerEvent event;
  final Offset at;

  AndroidPointerProperties properties(int id) => AndroidPointerProperties(
    id: id,
    toolType: switch (event.kind) {
      PointerDeviceKind.mouse => AndroidPointerProperties.kToolTypeMouse,
      PointerDeviceKind.stylus => AndroidPointerProperties.kToolTypeStylus,
      PointerDeviceKind.invertedStylus =>
        AndroidPointerProperties.kToolTypeEraser,
      _ => AndroidPointerProperties.kToolTypeFinger,
    },
  );

  AndroidPointerCoords get coords => AndroidPointerCoords(
    orientation: event.orientation,
    pressure: event.pressure,
    size: event.size,
    toolMajor: event.radiusMajor,
    toolMinor: event.radiusMinor,
    touchMajor: event.radiusMajor,
    touchMinor: event.radiusMinor,
    x: at.dx,
    y: at.dy,
  );
}

/// Competes for the fingers with what is around the map, like Flutter does for
/// any native view: the map hears nothing until the finger is its own.
class _MapGesture extends OneSequenceGestureRecognizer {
  _MapGesture(this._onEvent);

  final void Function(PointerEvent event) _onEvent;
  final Map<int, List<PointerEvent>> _waiting = {};
  final Set<int> _ours = {};

  @override
  String get debugDescription => 'map';

  @override
  void handleEvent(PointerEvent event) {
    if (_ours.contains(event.pointer)) {
      _onEvent(event);
    } else {
      (_waiting[event.pointer] ??= []).add(event);
    }
    if (event is PointerUpEvent || event is PointerCancelEvent) {
      // Kept until the arena decides when the finger left before that.
      stopTrackingPointer(event.pointer);
      _ours.remove(event.pointer);
    }
  }

  @override
  void acceptGesture(int pointer) {
    final waited = _waiting.remove(pointer);
    waited?.forEach(_onEvent);
    final left = waited?.lastOrNull;
    if (left is! PointerUpEvent && left is! PointerCancelEvent) {
      _ours.add(pointer);
    }
  }

  @override
  void rejectGesture(int pointer) {
    stopTrackingPointer(pointer);
    _waiting.remove(pointer);
    _ours.remove(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}
}
