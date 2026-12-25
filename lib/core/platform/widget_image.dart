import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// [widget] as a PNG [width] wide and as tall as it needs, without showing it.
///
/// It has a tree of its own, so the size of the letters the rider chose does
/// not reach the picture: whoever gets it has their own eyes and zoom.
Future<Uint8List> pngOf(
  Widget widget, {
  required ui.FlutterView view,
  required double width,
  double pixelRatio = 3,
}) async {
  final picture = RenderRepaintBoundary();
  final size = BoxConstraints(minWidth: width, maxWidth: width);
  final paper = RenderView(
    view: view,
    configuration: ViewConfiguration(
      logicalConstraints: size,
      physicalConstraints: size,
    ),
    child: picture,
  );
  final pipeline = PipelineOwner()..rootNode = paper;
  paper.prepareInitialFrame();
  final focus = FocusManager();
  final owner = BuildOwner(focusManager: focus);
  final root = RenderObjectToWidgetAdapter<RenderBox>(
    container: picture,
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        // What moves is drawn as it ends.
        data: const MediaQueryData(disableAnimations: true),
        child: widget,
      ),
    ),
  ).attachToRenderTree(owner);
  try {
    owner
      ..buildScope(root)
      ..finalizeTree();
    pipeline
      ..flushLayout()
      ..flushCompositingBits()
      ..flushPaint();
    final image = await picture.toImage(pixelRatio: pixelRatio);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return Uint8List.sublistView(bytes!);
  } finally {
    RenderObjectToWidgetAdapter<RenderBox>(container: picture)
        .attachToRenderTree(owner, root);
    owner
      ..buildScope(root)
      ..finalizeTree();
    pipeline.rootNode = null;
    paper.dispose();
    pipeline.dispose();
    focus.dispose();
  }
}
