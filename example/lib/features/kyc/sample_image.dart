import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

/// Draws an obviously fake picture, for trying the flow without a camera or a
/// real identity document.
Future<File> createSampleImage({required bool selfie}) async {
  final size = selfie ? const Size(600, 600) : const Size(800, 500);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFE9E4F5));
  final ink = Paint()..color = const Color(0xFF7C6BB0);

  final head = selfie ? const Offset(300, 240) : const Offset(160, 220);
  final scale = selfie ? 1.6 : 1.0;
  canvas.drawCircle(head, 60 * scale, ink);
  canvas.drawOval(
    Rect.fromCenter(
      center: head.translate(0, 135 * scale),
      width: 200 * scale,
      height: 130 * scale,
    ),
    ink,
  );
  if (!selfie) {
    for (var i = 0; i < 4; i++) {
      canvas.drawRect(
        Rect.fromLTWH(320, 160 + i * 60.0, i.isEven ? 380 : 280, 24),
        ink,
      );
    }
  }
  TextPainter(
    text: const TextSpan(
      text: 'SAMPLE - NOT A REAL ID',
      style: TextStyle(
        color: Color(0xFFB91C1C),
        fontSize: 34,
        fontWeight: FontWeight.w800,
      ),
    ),
    textDirection: TextDirection.ltr,
  )
    ..layout()
    ..paint(canvas, const Offset(40, 30));

  final image = await recorder.endRecording().toImage(
        size.width.round(),
        size.height.round(),
      );
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  final directory = await getTemporaryDirectory();
  final file = File(
    '${directory.path}/${selfie ? 'sample_selfie' : 'sample_id_card'}.png',
  );
  return file.writeAsBytes(bytes!.buffer.asUint8List(), flush: true);
}
