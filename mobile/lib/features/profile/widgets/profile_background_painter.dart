import 'package:flutter/material.dart';

/// Shared landscape artwork for background selection previews and the
/// player's profile card. Keeping one painter guarantees both places show
/// the same mountain composition for the selected background.
class ProfileBackgroundPainter extends CustomPainter {
  const ProfileBackgroundPainter({required this.styleId});

  final String styleId;

  @override
  void paint(Canvas canvas, Size size) {
    final colors = styleId == 'moonlit_night'
        ? const [Color(0xFF142B4D), Color(0xFF243E64), Color(0xFF0A1C32)]
        : styleId == 'green_forest'
            ? const [Color(0xFF124B35), Color(0xFF1D6545), Color(0xFF08271E)]
            : styleId == 'mysterious_dream'
                ? const [Color(0xFF30263F), Color(0xFF58415E), Color(0xFF171D31)]
                : styleId == 'mountain_dawn'
                    ? const [Color(0xFF8B6044), Color(0xFF394F53), Color(0xFF172E2C)]
                    : styleId == 'autumn_evening'
                        ? const [Color(0xFF88583A), Color(0xFF553D32), Color(0xFF1F2822)]
                        : const [Color(0xFF174C36), Color(0xFF246849), Color(0xFF0B2B20)];

    final rect = Offset.zero & size;
    final base = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(rect);
    canvas.drawRect(rect, base);

    final far = Paint()..color = Colors.white.withValues(alpha: 0.10);
    final ridgeOne = Path()
      ..moveTo(0, size.height * 0.68)
      ..lineTo(size.width * 0.25, size.height * 0.28)
      ..lineTo(size.width * 0.43, size.height * 0.59)
      ..lineTo(size.width * 0.66, size.height * 0.20)
      ..lineTo(size.width, size.height * 0.66)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(ridgeOne, far);

    final near = Paint()..color = Colors.black.withValues(alpha: 0.20);
    final ridgeTwo = Path()
      ..moveTo(0, size.height * 0.82)
      ..lineTo(size.width * 0.30, size.height * 0.54)
      ..lineTo(size.width * 0.52, size.height * 0.83)
      ..lineTo(size.width * 0.78, size.height * 0.50)
      ..lineTo(size.width, size.height * 0.78)
      ..lineTo(size.width, size.height)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(ridgeTwo, near);

    final sunColor = styleId == 'moonlit_night'
        ? const Color(0xFFD7E1F7)
        : const Color(0xFFE7C58F);
    canvas.drawCircle(
      Offset(size.width * 0.78, size.height * 0.24),
      _min(size.width, size.height) * 0.075,
      Paint()..color = sunColor.withValues(alpha: 0.88),
    );
  }

  double _min(double a, double b) => a < b ? a : b;

  @override
  bool shouldRepaint(covariant ProfileBackgroundPainter oldDelegate) =>
      oldDelegate.styleId != styleId;
}
