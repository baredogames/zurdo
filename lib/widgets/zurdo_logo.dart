import 'package:flutter/material.dart';

import '../theme.dart';

/// Z cubista con los colores de la bandera republicana (dibujada en un lienzo de 200x200).
class ZurdoLogo extends StatelessWidget {
  const ZurdoLogo({super.key, this.size = 32});
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _ZPainter());
}

class _ZPainter extends CustomPainter {
  static const _shapes = <(List<Offset>, Color)>[
    ([Offset(18, 34), Offset(168, 20), Offset(150, 64), Offset(30, 72)], ZColors.rojo),
    ([Offset(104, 26), Offset(168, 20), Offset(150, 64), Offset(116, 60)], ZColors.rojoOscuro),
    ([Offset(150, 64), Offset(116, 60), Offset(36, 150), Offset(80, 152)], ZColors.amarillo),
    ([Offset(116, 60), Offset(134, 62), Offset(70, 151), Offset(52, 150)], ZColors.amarilloOscuro),
    ([Offset(36, 150), Offset(178, 136), Offset(186, 180), Offset(24, 184)], ZColors.moradoClaro),
    ([Offset(112, 143), Offset(178, 136), Offset(186, 180), Offset(122, 182)], ZColors.moradoMarca),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 200;
    for (final (pts, color) in _shapes) {
      final path = Path()..addPolygon(pts.map((p) => p * s).toList(), true);
      canvas.drawPath(path, Paint()..color = color);
    }
    final line = Paint()
      ..color = ZColors.tintaMarca
      ..strokeWidth = 3 * s
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(30, 72) * s, const Offset(150, 64) * s, line);
    canvas.drawLine(const Offset(80, 152) * s, const Offset(150, 64) * s, line);
    canvas.drawLine(const Offset(36, 150) * s, const Offset(178, 136) * s, line);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Franja tricolor bajo el nombre.
class TricolorBar extends StatelessWidget {
  const TricolorBar({super.key, this.width = 180, this.height = 6});
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: height,
        child: const Row(children: [
          Expanded(child: ColoredBox(color: ZColors.rojo)),
          Expanded(child: ColoredBox(color: ZColors.amarillo)),
          Expanded(child: ColoredBox(color: ZColors.moradoMarca)),
        ]),
      );
}

/// Portada cubista del perfil.
class CubistBanner extends StatelessWidget {
  const CubistBanner({super.key, this.height = 140});
  final double height;

  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(double.infinity, height),
        painter: _BannerPainter(),
      );
}

class _BannerPainter extends CustomPainter {
  static const _shapes = <(List<Offset>, Color)>[
    ([Offset(0, 0), Offset(170, 0), Offset(120, 80), Offset(0, 60)], ZColors.rojo),
    ([Offset(90, 0), Offset(170, 0), Offset(120, 80)], ZColors.rojoOscuro),
    ([Offset(170, 0), Offset(300, 0), Offset(230, 140), Offset(110, 140), Offset(120, 80)], ZColors.amarillo),
    ([Offset(170, 0), Offset(220, 0), Offset(160, 140), Offset(110, 140), Offset(120, 80)], ZColors.amarilloOscuro),
    ([Offset(300, 0), Offset(390, 0), Offset(390, 140), Offset(230, 140)], ZColors.moradoMarca),
    ([Offset(330, 0), Offset(390, 0), Offset(390, 90)], ZColors.moradoClaro),
    ([Offset(0, 60), Offset(120, 80), Offset(110, 140), Offset(0, 140)], ZColors.cremaMarca),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 390, size.height / 140);
    for (final (pts, color) in _shapes) {
      canvas.drawPath(Path()..addPolygon(pts, true), Paint()..color = color);
    }
    final line = Paint()
      ..color = ZColors.tintaMarca
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    canvas.drawLine(const Offset(120, 80), const Offset(170, 0), line);
    canvas.drawLine(const Offset(230, 140), const Offset(300, 0), line);
    canvas.drawLine(const Offset(0, 60), const Offset(120, 80), line);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
