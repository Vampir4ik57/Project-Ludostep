import 'package:flutter/material.dart';

/// Reusable 52x52 circular action button matching the Ludo-Step home header.
class GameHeaderActionButton extends StatelessWidget {
  const GameHeaderActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final Widget icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: onPressed,
          customBorder: const CircleBorder(),
          child: Ink(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: const Color(0xFF17362B),
              shape: BoxShape.circle,
              border: Border.all(
                color: const Color(0xFF496858),
                width: 1.35,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.13),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Center(child: icon),
          ),
        ),
      ),
    );
  }
}

/// Backpack with a small lock badge, matching the home screen inventory icon.
class InventoryHeaderIcon extends StatelessWidget {
  const InventoryHeaderIcon({super.key});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 31,
      height: 31,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          const Center(
            child: Icon(
              Icons.backpack_outlined,
              color: Color(0xFFE0EAE4),
              size: 29,
            ),
          ),
          Positioned(
            right: -2,
            bottom: -1,
            child: Container(
              width: 15,
              height: 15,
              decoration: BoxDecoration(
                color: const Color(0xFF204A38),
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFF7EDAB3),
                  width: 1,
                ),
              ),
              child: const Center(
                child: Icon(
                  Icons.lock_rounded,
                  color: Color(0xFFE0EAE4),
                  size: 9,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom-drawn profile outline, matching the home screen header.
class ProfileHeaderIcon extends StatelessWidget {
  const ProfileHeaderIcon({super.key});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(30, 30),
      painter: _ProfileHeaderIconPainter(),
    );
  }
}

class _ProfileHeaderIconPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const color = Color(0xFFE0EAE4);

    final outline = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.29),
      size.width * 0.135,
      outline,
    );

    final shoulders = Path()
      ..moveTo(size.width * 0.17, size.height * 0.86)
      ..lineTo(size.width * 0.17, size.height * 0.78)
      ..cubicTo(
        size.width * 0.17,
        size.height * 0.61,
        size.width * 0.33,
        size.height * 0.53,
        size.width * 0.50,
        size.height * 0.53,
      )
      ..cubicTo(
        size.width * 0.67,
        size.height * 0.53,
        size.width * 0.83,
        size.height * 0.61,
        size.width * 0.83,
        size.height * 0.78,
      )
      ..lineTo(size.width * 0.83, size.height * 0.86)
      ..close();

    canvas.drawPath(shoulders, outline);
  }

  @override
  bool shouldRepaint(covariant _ProfileHeaderIconPainter oldDelegate) => false;
}
