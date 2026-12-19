import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme/app_theme.dart';

/// Physical-feeling push button that "sinks" on press (inset shadow).
class TactileButton extends StatefulWidget {
  const TactileButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.width,
    this.height = 56,
    this.color = AppColors.surfaceRaised,
    this.textColor = AppColors.text,
    this.accent,
    this.fontSize = 16,
    this.letterSpacing = 1.5,
    this.radius = 10,
    this.enabled = true,
    this.icon,
    this.subLabel,
  });

  final String label;
  final VoidCallback? onPressed;
  final double? width;
  final double height;
  final Color color;
  final Color textColor;
  final Color? accent;
  final double fontSize;
  final double letterSpacing;
  final double radius;
  final bool enabled;
  final IconData? icon;
  final String? subLabel;

  @override
  State<TactileButton> createState() => _TactileButtonState();
}

class _TactileButtonState extends State<TactileButton> {
  bool _pressed = false;

  void _setPressed(bool v) {
    if (_pressed == v) return;
    setState(() => _pressed = v);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && widget.onPressed != null;
    final base = widget.color;
    final accent = widget.accent;
    final pressed = _pressed && enabled;

    final bg = pressed ? Color.lerp(base, Colors.black, 0.22)! : base;
    final borderColor = pressed ? const Color(0xFF0A0B0D) : AppColors.bezelDark;
    final textColor = enabled ? widget.textColor : AppColors.textDim;

    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: Listener(
        onPointerDown: enabled ? (_) => _setPressed(true) : null,
        onPointerUp: enabled ? (_) => _setPressed(false) : null,
        onPointerCancel: enabled ? (_) => _setPressed(false) : null,
        child: GestureDetector(
          onTap: enabled
              ? () {
                  HapticFeedback.lightImpact();
                  widget.onPressed?.call();
                }
              : null,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 60),
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(0, pressed ? 1.5 : 0, 0),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(color: borderColor, width: 1),
              boxShadow: pressed
                  ? const [
                      // Inset feel simulated with tight dark shadow and no lift.
                      BoxShadow(color: Color(0xCC000000), offset: Offset(0, 1), blurRadius: 2),
                    ]
                  : [
                      const BoxShadow(color: Color(0xD0000000), offset: Offset(3, 5), blurRadius: 8),
                      const BoxShadow(color: Color(0x10FFFFFF), offset: Offset(-1.5, -1.5), blurRadius: 3),
                    ],
              gradient: pressed
                  ? LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.lerp(bg, Colors.black, 0.18)!,
                        bg,
                        Color.lerp(bg, Colors.white, 0.01)!,
                      ],
                    )
                  : LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color.lerp(bg, Colors.white, 0.05)!,
                        bg,
                        Color.lerp(bg, Colors.black, 0.18)!,
                      ],
                      stops: const [0.0, 0.45, 1.0],
                    ),
            ),
            child: Stack(
              children: [
                // Top specular bevel (subtle, matte)
                if (!pressed)
                  Positioned(
                    left: 2,
                    right: 2,
                    top: 2,
                    height: 2,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.vertical(top: Radius.circular(widget.radius - 2)),
                        gradient: LinearGradient(
                          colors: [
                            Colors.white.withOpacity(0.06),
                            Colors.white.withOpacity(0.0),
                          ],
                        ),
                      ),
                    ),
                  ),
                // Inner recess rim when pressed
                if (pressed)
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(widget.radius),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0x55000000), Color(0x00000000), Color(0x11000000)],
                          stops: [0.0, 0.35, 1.0],
                        ),
                      ),
                    ),
                  ),
                Center(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: widget.width != null && widget.width! < 40 ? 2 : 6),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (widget.icon != null)
                            Icon(widget.icon, size: 20, color: accent ?? textColor)
                          else
                            Text(
                              widget.label,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: widget.fontSize,
                                fontWeight: FontWeight.w800,
                                letterSpacing: widget.letterSpacing,
                                color: accent ?? textColor,
                                shadows: pressed
                                    ? const [Shadow(color: Colors.black, offset: Offset(0, 1), blurRadius: 1)]
                                    : const [
                                        Shadow(color: Color(0xAA000000), offset: Offset(0, 1), blurRadius: 1),
                                        Shadow(color: Color(0x18FFFFFF), offset: Offset(0, -0.5), blurRadius: 0),
                                      ],
                              ),
                            ),
                          if (widget.subLabel != null) ...[
                            const SizedBox(height: 2),
                            Text(
                              widget.subLabel!,
                              style: const TextStyle(fontSize: 9, letterSpacing: 1.2, color: AppColors.textDim, fontWeight: FontWeight.w700),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                if (accent != null)
                  Positioned(
                    left: 10,
                    right: 10,
                    bottom: 6,
                    child: Container(
                      height: 2,
                      decoration: BoxDecoration(
                        color: enabled ? accent.withOpacity(pressed ? 0.8 : 0.55) : accent.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(2),
                        boxShadow: [
                          BoxShadow(color: accent.withOpacity(0.18), blurRadius: 4, offset: const Offset(0, 0)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A matte raised panel.
class MattePanel extends StatelessWidget {
  const MattePanel({
    super.key,
    required this.child,
    this.title,
    this.padding = const EdgeInsets.all(12),
    this.radius = 10,
    this.recessed = false,
    this.color,
    this.expandChild = true,
  });

  final Widget child;
  final String? title;
  final EdgeInsets padding;
  final double radius;
  final bool recessed;
  final Color? color;
  final bool expandChild;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: recessed ? Tactile.recessed(radius: radius) : Tactile.raised(radius: radius, color: color ?? AppColors.panel),
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null) ...[
            Text(title!.toUpperCase(), style: Tactile.panelTitle),
            const SizedBox(height: 8),
            Container(height: 1, color: const Color(0xFF0A0B0D)),
            const SizedBox(height: 10),
          ],
          if (expandChild) Expanded(child: child) else child,
        ],
      ),
    );
  }
}
/// Small status dot / lamp indicator.
class StatusLamp extends StatelessWidget {
  const StatusLamp({super.key, required this.on, this.color = AppColors.good, this.size = 10, this.label});

  final bool on;
  final Color color;
  final double size;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final lamp = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: on ? color : const Color(0xFF2A1F1D),
        border: Border.all(color: const Color(0xFF0A0A0A), width: 1),
        boxShadow: on
            ? [
                BoxShadow(color: color.withOpacity(0.7), blurRadius: 8, spreadRadius: 1),
                BoxShadow(color: color.withOpacity(0.3), blurRadius: 14, spreadRadius: 2),
              ]
            : const [BoxShadow(color: Colors.black54, offset: Offset(0, 1), blurRadius: 2)],
        gradient: RadialGradient(
          center: const Alignment(-0.3, -0.3),
          colors: on
              ? [Color.lerp(color, Colors.white, 0.5)!, color, Color.lerp(color, Colors.black, 0.4)!]
              : const [Color(0xFF3A2E2B), Color(0xFF1A1514)],
        ),
      ),
    );
    if (label == null) return lamp;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        lamp,
        const SizedBox(width: 8),
        Text(label!, style: const TextStyle(fontSize: 11, color: AppColors.textMuted, fontWeight: FontWeight.w600, letterSpacing: 0.8)),
      ],
    );
  }
}
