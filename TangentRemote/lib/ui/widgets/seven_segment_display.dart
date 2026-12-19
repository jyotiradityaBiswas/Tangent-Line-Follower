import 'package:flutter/material.dart';
import '../../theme/app_theme.dart';

class SevenSegmentDisplay extends StatelessWidget {
  const SevenSegmentDisplay({
    super.key,
    required this.value,
    this.label,
    this.height = 64,
    this.color = AppColors.segOn,
    this.offColor = AppColors.segOff,
    this.showBezel = true,
    this.onTap,
  });

  final String value;
  final String? label;
  final double height;
  final Color color;
  final Color offColor;
  final bool showBezel;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final chars = value.split('');
    final digitH = height;
    final digitW = digitH * 0.52;
    final sepW = digitH * 0.20;

    Widget row = Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (final ch in chars)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: SizedBox(
              width: (ch == ':' || ch == '.') ? sepW : digitW,
              height: digitH,
              child: CustomPaint(
                painter: (ch == ':' || ch == '.')
                    ? _SepPainter(ch: ch, on: color, off: offColor)
                    : _SegPainter(ch: ch, on: color, off: offColor),
              ),
            ),
          ),
      ],
    );

    row = Padding(
      padding: EdgeInsets.symmetric(horizontal: showBezel ? 8 : 2, vertical: showBezel ? 6 : 2),
      child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: row),
    );

    Widget display = showBezel
        ? Container(
            decoration: Tactile.recessed(radius: 6),
            padding: const EdgeInsets.all(2),
            child: Container(
              decoration: const BoxDecoration(
                borderRadius: BorderRadius.all(Radius.circular(4)),
                color: Color(0xFF0E0B09),
              ),
              child: row,
            ),
          )
        : row;

    if (onTap != null) {
      display = GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: display,
      );
    }

    if (label == null) return display;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(padding: const EdgeInsets.only(left: 2, bottom: 4), child: Text(label!, style: Tactile.engravedLabel)),
        display,
      ],
    );
  }
}

class _SegPainter extends CustomPainter {
  _SegPainter({required this.ch, required this.on, required this.off});
  final String ch;
  final Color on;
  final Color off;

  static const Map<String, int> _m = {
    '0': 0x3F, '1': 0x06, '2': 0x5B, '3': 0x4F, '4': 0x66,
    '5': 0x6D, '6': 0x7D, '7': 0x07, '8': 0x7F, '9': 0x6F,
    '-': 0x40, ' ': 0x00, '_': 0x08,
    'A': 0x77, 'B': 0x7C, 'C': 0x39, 'D': 0x5E, 'E': 0x79, 'F': 0x71,
    'H': 0x76, 'I': 0x30, 'L': 0x38, 'P': 0x73,
  };

  @override
  void paint(Canvas canvas, Size size) {
    final t = (size.width * 0.16).clamp(2.0, 6.0);
    final g = t * 0.28;
    final w = size.width;
    final h = size.height;
    final m = h / 2;

    Path hSeg(double x1, double x2, double y) => Path()
      ..moveTo(x1 + g, y)
      ..lineTo(x2 - g, y)
      ..lineTo(x2 - g - t * 0.45, y + t / 2)
      ..lineTo(x2 - g, y + t)
      ..lineTo(x1 + g, y + t)
      ..lineTo(x1 + g + t * 0.45, y + t / 2)
      ..close();

    Path vSeg(double x, double y1, double y2) => Path()
      ..moveTo(x, y1 + g)
      ..lineTo(x + t / 2, y1 + g + t * 0.45)
      ..lineTo(x + t, y1 + g)
      ..lineTo(x + t, y2 - g)
      ..lineTo(x + t / 2, y2 - g - t * 0.45)
      ..lineTo(x, y2 - g)
      ..close();

    final a = hSeg(0, w, 0);
    final b = vSeg(w - t, 0, m);
    final c = vSeg(w - t, m - t / 2, h - t / 2);
    final d = hSeg(0, w, h - t);
    final e = vSeg(0, m - t / 2, h - t / 2);
    final f = vSeg(0, 0, m);
    final gg = hSeg(0, w, m - t / 2);

    final segs = [a, b, c, d, e, f, gg];
    final bits = [0x01, 0x02, 0x04, 0x08, 0x10, 0x20, 0x40];
    final mask = _m[ch.toUpperCase()] ?? 0x00;

    if (ch.toUpperCase() == 'K') {
      _draw(canvas, f, true);
      _draw(canvas, e, true);
      _draw(canvas, gg, true);
      final midX = w * 0.45;
      _draw(canvas, Path()
        ..moveTo(midX, m - t * 0.2)
        ..lineTo(midX + t, m - t * 0.2)
        ..lineTo(w - t * 0.2, t + g)
        ..lineTo(w - t * 1.2, t + g)
        ..close(), true);
      _draw(canvas, Path()
        ..moveTo(midX, m + t * 0.2)
        ..lineTo(midX + t, m + t * 0.2)
        ..lineTo(w - t * 0.2, h - t - g)
        ..lineTo(w - t * 1.2, h - t - g)
        ..close(), true);
      return;
    }

    for (var i = 0; i < 7; i++) {
      _draw(canvas, segs[i], (mask & bits[i]) != 0);
    }
  }

  void _draw(Canvas canvas, Path p, bool lit) {
    final paint = Paint()
      ..style = PaintingStyle.fill
      ..color = lit ? on : off;
    canvas.drawPath(p, paint);
  }

  @override
  bool shouldRepaint(covariant _SegPainter old) => old.ch != ch || old.on != on || old.off != off;
}

class _SepPainter extends CustomPainter {
  _SepPainter({required this.ch, required this.on, required this.off});
  final String ch;
  final Color on;
  final Color off;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = on;
    if (ch == ':') {
      final r = size.width * 0.14;
      for (final y in [size.height * 0.35, size.height * 0.68]) {
        canvas.drawCircle(Offset(size.width / 2, y), r, p);
      }
    } else {
      canvas.drawCircle(Offset(size.width / 2, size.height - size.width * 0.2), size.width * 0.14, p);
    }
  }
  @override
  bool shouldRepaint(covariant _SepPainter old) => old.ch != ch || old.on != on;
}
