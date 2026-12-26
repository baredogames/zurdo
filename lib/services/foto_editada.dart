import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;

import '../models/edicion_foto.dart';

/// Lado máximo de una foto editada: el mismo que al elegirla en la galería.
const ladoMaximoFoto = 1600;

/// Abre una foto (JPG, PNG, WebP, HEIC si el sistema lo admite…), reducida si es muy
/// grande para no agotar la memoria en Safari de iPhone.
Future<ui.Image> abrirFoto(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (w, h) {
      final mayor = w > h ? w : h;
      if (mayor <= ladoMaximoFoto) return ui.TargetImageSize(width: w, height: h);
      final e = ladoMaximoFoto / mayor;
      return ui.TargetImageSize(width: (w * e).round().clamp(1, w), height: (h * e).round().clamp(1, h));
    },
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// Texto ya medido. Lo usan la pantalla, la detección de toques y la exportación, para
/// que la foto publicada salga igual que se ve.
TextPainter medirTexto(TextoFoto t, Size foto) => TextPainter(
      text: TextSpan(
        text: t.texto,
        style: TextStyle(
          fontSize: t.tam,
          height: 1.15,
          fontWeight: FontWeight.w700,
          color: t.color,
          // Sombra del color contrario: se lee sobre cualquier foto.
          shadows: [
            Shadow(
              blurRadius: t.tam * 0.12,
              color: t.color.computeLuminance() > 0.4 ? const Color(0xB3000000) : const Color(0xB3FFFFFF),
            ),
          ],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: foto.width * 0.95);

/// Zona que ocupa un texto en la foto.
Rect zonaDeTexto(TextoFoto t, Size foto) {
  final p = medirTexto(t, foto);
  final r = Rect.fromCenter(center: t.centro, width: p.width, height: p.height);
  p.dispose();
  return r;
}

/// Dibuja la foto y sus capas, en píxeles de la foto original.
void pintarFoto(Canvas canvas, ui.Image foto, List<CapaFoto> capas) {
  final tamano = Size(foto.width.toDouble(), foto.height.toDouble());
  // Los PNG con transparencia quedan sobre blanco (JPG no la admite).
  canvas.drawRect(Offset.zero & tamano, Paint()..color = const Color(0xFFFFFFFF));
  canvas.drawImage(foto, Offset.zero, Paint()..filterQuality = FilterQuality.medium);
  for (final c in capas) {
    switch (c) {
      case Trazo(:final puntos, :final color, :final grosor):
        if (puntos.length == 1) {
          canvas.drawCircle(puntos.first, grosor / 2, Paint()..color = color);
          continue;
        }
        final camino = Path()..moveTo(puntos.first.dx, puntos.first.dy);
        // Curvas entre puntos medios: el trazo no sale a picos.
        for (var i = 1; i < puntos.length - 1; i++) {
          final medio = (puntos[i] + puntos[i + 1]) / 2;
          camino.quadraticBezierTo(puntos[i].dx, puntos[i].dy, medio.dx, medio.dy);
        }
        camino.lineTo(puntos.last.dx, puntos.last.dy);
        canvas.drawPath(
          camino,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = grosor
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      case TextoFoto():
        final p = medirTexto(c, tamano);
        p.paint(canvas, c.centro - Offset(p.width / 2, p.height / 2));
        p.dispose();
    }
  }
}

/// La foto con sus cambios, en JPG.
Future<Uint8List> exportarFoto(ui.Image foto, EstadoFoto estado) async {
  final r = estado.recorte;
  final ancho = r.width.round().clamp(1, foto.width);
  final alto = r.height.round().clamp(1, foto.height);
  final grabadora = ui.PictureRecorder();
  final canvas = Canvas(grabadora, Rect.fromLTWH(0, 0, ancho.toDouble(), alto.toDouble()));
  canvas.translate(-r.left, -r.top);
  pintarFoto(canvas, foto, estado.capas);
  final dibujo = grabadora.endRecording();
  final ui.Image imagen;
  try {
    imagen = await dibujo.toImage(ancho, alto);
  } finally {
    dibujo.dispose();
  }
  final ByteData? datos;
  try {
    datos = await imagen.toByteData();
  } finally {
    imagen.dispose();
  }
  if (datos == null) throw StateError('No se pudo leer la foto editada');
  return compute(_aJpg, (datos.buffer.asUint8List(datos.offsetInBytes, datos.lengthInBytes), ancho, alto));
}

Uint8List _aJpg((Uint8List, int, int) d) => img.encodeJpg(
      img.Image.fromBytes(width: d.$2, height: d.$3, bytes: d.$1.buffer, bytesOffset: d.$1.offsetInBytes, numChannels: 4),
      quality: 85,
    );
