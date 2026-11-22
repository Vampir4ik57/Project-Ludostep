import 'package:flutter/material.dart';

class PrimaryButton extends StatelessWidget
{
  final String text;
  final VoidCallback? onPressed;
  final Color? backgroundColor;
  final IconData? icon;

  const PrimaryButton({
    super.key,
    required this.text,
    required this.onPressed,
    this.backgroundColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context)
  {
    return SizedBox(
      width: 176,
      height: 48,

      child: ElevatedButton(
        onPressed: onPressed,

        style: ElevatedButton.styleFrom(
          padding: EdgeInsets.zero,

          backgroundColor:
              backgroundColor ?? const Color(0xFF008FF5),

          foregroundColor: Colors.white,

          disabledBackgroundColor: const Color(0xFF65736F),

          shape: const StadiumBorder(),
        ),

        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,

          children: [

            // Значок отображается только при необходимости

            if (icon != null) ...[
              Icon(
                icon,
                size: 18,
                color: Colors.white,
              ),

              const SizedBox(width: 8),
            ],

            // Текст кнопки

            Text(
              text,
              maxLines: 1,

              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}