import 'package:flutter/material.dart';

class PrimaryButton extends StatelessWidget
{
  final String text;
  final VoidCallback onPressed;

  const PrimaryButton({
    super.key,
    required this.text,
    required this.onPressed,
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
          backgroundColor: const Color(0xFF008FF5),
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
        ),

        child: Text(
          text,

          maxLines: 1,

          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}