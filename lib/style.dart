import 'dart:math' as math;
import 'package:flutter/material.dart';

const ink = Color(0xff0b0c1c);
const surface = Color(0xff18192e);
const line = Color(0xff343653);
const muted = Color(0xffaeb0cc);
const mint = Color(0xff51f3d1);
const mango = Color(0xffffbe65);
const coral = Color(0xffff6387);
const violet = Color(0xffae95ff);
const accents = [
  mint,
  mango,
  coral,
  violet,
  Color(0xff73caff),
  Color(0xffffa5dd),
  Color(0xffb6e78e),
  Color(0xfff59863),
];
const small = TextStyle(
  fontSize: 12,
  fontWeight: FontWeight.w800,
  letterSpacing: 1.6,
);

ThemeData deckTheme() => ThemeData(
  colorScheme: const ColorScheme.dark(
    primary: mint,
    onPrimary: ink,
    surface: surface,
  ),
  scaffoldBackgroundColor: ink,
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: surface,
    enabledBorder: OutlineInputBorder(
      borderSide: const BorderSide(color: line),
      borderRadius: BorderRadius.circular(14),
    ),
    focusedBorder: OutlineInputBorder(
      borderSide: const BorderSide(color: mint, width: 2),
      borderRadius: BorderRadius.circular(14),
    ),
    labelStyle: const TextStyle(color: muted),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 54),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
    ),
  ),
  focusColor: violet.withAlpha(120),
);

class Brand extends StatelessWidget {
  const Brand({super.key});
  @override
  Widget build(BuildContext context) => const Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(Icons.sports_esports_rounded, color: mint, size: 30),
      SizedBox(width: 8),
      Text(
        'RetroDeck',
        style: TextStyle(
          fontWeight: FontWeight.w900,
          fontSize: 22,
          letterSpacing: -1,
        ),
      ),
      Text(
        ' TV',
        style: TextStyle(
          fontWeight: FontWeight.w900,
          fontSize: 22,
          color: mint,
          letterSpacing: -1,
        ),
      ),
    ],
  );
}

class Sunset extends StatelessWidget {
  const Sunset({super.key});
  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: CustomPaint(painter: _Horizon(), child: SizedBox.expand()),
  );
}

class _Horizon extends CustomPainter {
  const _Horizon();
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final bounds = Offset.zero & size;
    final center = Offset(w / 2, h * .52);
    final p = Paint();
    canvas.save();
    canvas.clipRect(bounds);
    canvas.drawRect(
      bounds,
      p
        ..shader = const RadialGradient(
          colors: [Color(0xffb53b89), Color(0xff422169), ink],
          stops: [0, .48, 1],
          radius: .77,
        ).createShader(bounds),
    );
    p.shader = null;
    final rng = math.Random(55);
    for (var i = 0; i < 70; i++) {
      final x = rng.nextDouble() * w, y = rng.nextDouble() * h * .69;
      final d = i % 7 == 0 ? 3.0 : 1.0;
      p.color = Colors.white.withAlpha(90 + rng.nextInt(135));
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, y), width: d * 2, height: 1.5),
        p,
      );
      canvas.drawRect(
        Rect.fromCenter(center: Offset(x, y), width: 1.5, height: d * 2),
        p,
      );
    }
    final r = math.min(h * .44, w * .26);
    final sun = Rect.fromCircle(center: center, radius: r);
    canvas.save();
    canvas.clipPath(Path()..addOval(sun));
    p.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [Color(0xffffdf80), Color(0xffff6f62), Color(0xffff2997)],
    ).createShader(sun);
    canvas.drawRect(sun, p);
    p.shader = null;
    for (int i = 0; i < 9; i++) {
      canvas.drawRect(
        Rect.fromLTWH(
          sun.left,
          center.dy - r * .32 + i * r * .125,
          r * 2,
          r * (.012 + i * .008),
        ),
        p..color = const Color(0xff65205e),
      );
    }
    canvas.restore();
    for (int j = 0; j < 2; j++) {
      final path = Path()..moveTo(0, h);
      for (int i = 0; i <= 100; i++) {
        final x = i / 100;
        final y =
            .72 -
            (x - .5).abs() * (.58 + .23 * math.sin(i * .34 + j)) +
            j * .12 -
            rng.nextDouble() * .04;
        path.lineTo(x * w, y * h);
        path.lineTo((x + .01) * w, y * h);
      }
      path.lineTo(w, h);
      canvas.drawPath(
        path,
        p..color = j == 0 ? const Color(0xff402066) : const Color(0xff1d173e),
      );
    }
    canvas.drawRect(
      Rect.fromLTWH(0, h * .74, w, h * .26),
      p..color = const Color(0xff15122b),
    );
    p.color = const Color(0xff693a99);
    for (int i = -12; i <= 12; i++) {
      canvas.drawLine(
        Offset(w * (.5 + i * .043), h * .74),
        Offset(w * (.5 + i * .16), h),
        p,
      );
    }
    for (final t in [.74, .76, .79, .84, .92]) {
      canvas.drawLine(Offset(0, h * t), Offset(w, h * t), p);
    }
    p.shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [ink, Color(0x000b0c1c), Color(0x000b0c1c), ink],
      stops: [0, .16, .72, 1],
    ).createShader(bounds);
    canvas.drawRect(bounds, p);
    p.shader = null;
    // Original pixel controller, drawn on a 28 × 14 grid.
    canvas.translate(w / 2, h * .54);
    canvas.rotate(-.12);
    final scale = math.min(h / 33, w / 62);
    canvas.scale(scale);
    canvas.translate(-14, -7);
    void block(double x, double y, double dx, double dy, Color color) {
      canvas.drawRect(Rect.fromLTWH(x, y, dx, dy), p..color = color);
    }

    for (final (offset, c) in [
      (2.0, ink),
      (1.0, const Color(0xff7764a2)),
      (0.0, const Color(0xfff9edff)),
    ]) {
      block(2, offset, 24, 11, c);
      block(1, 1 + offset, 26, 11, c);
      block(0, 3 + offset, 8, 10, c);
      block(20, 3 + offset, 8, 10, c);
      block(1, 12 + offset, 6, 2, c);
      block(21, 12 + offset, 6, 2, c);
    }
    block(1, 2, 26, 8, ink);
    block(3, 5, 6, 2, mint);
    block(5, 3, 2, 6, mint);
    block(18, 6, 3, 3, coral);
    block(22, 3, 3, 3, mango);
    block(11, 7, 2, 1, violet);
    block(14, 7, 2, 1, violet);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Horizon oldDelegate) => false;
}
