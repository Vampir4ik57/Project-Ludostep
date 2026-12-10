import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/network/api_client.dart';

/// Аватар, получаемый из защищённого backend endpoint.
/// Если фотографии нет или endpoint ещё не развёрнут, показывает заглушку.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({
    super.key,
    required this.userId,
    this.memoryBytes,
    this.size = 62,
    this.borderColor = const Color(0xFF45D5A0),
    this.backgroundColor = const Color(0xFF103E2F),
    this.iconColor = const Color(0xFF8AE8C2),
    this.iconSize,
    this.borderWidth = 2,
    this.frameOverlayAsset,
  });

  final int? userId;
  final Uint8List? memoryBytes;
  final double size;
  final Color borderColor;
  final Color backgroundColor;
  final Color iconColor;
  final double? iconSize;
  final double borderWidth;
  final String? frameOverlayAsset;

  @override
  Widget build(BuildContext context) {
    Widget buildImage(Uint8List? bytes) {
      if (bytes == null || bytes.isEmpty) {
        return Icon(
          Icons.person_outline_rounded,
          color: iconColor,
          size: iconSize ?? size * 0.58,
        );
      }

      return Image.memory(
        bytes,
        width: size,
        height: size,
        fit: BoxFit.cover,
        gaplessPlayback: true,
        errorBuilder: (_, __, ___) => Icon(
          Icons.person_outline_rounded,
          color: iconColor,
          size: iconSize ?? size * 0.58,
        ),
      );
    }

    final content = memoryBytes != null
        ? buildImage(memoryBytes)
        : userId == null
            ? buildImage(null)
            : FutureBuilder<Uint8List?>(
                future: ApiClient.instance.getAvatarBytes(userId: userId!),
                builder: (context, snapshot) {
                  if (snapshot.connectionState == ConnectionState.waiting) {
                    return SizedBox(
                      width: size * 0.32,
                      height: size * 0.32,
                      child: CircularProgressIndicator(
                        strokeWidth: 1.7,
                        color: borderColor.withValues(alpha: 0.8),
                      ),
                    );
                  }
                  return buildImage(snapshot.data);
                },
              );

    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: backgroundColor,
        border: Border.all(color: borderColor, width: borderWidth),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          ClipOval(child: Center(child: content)),
          if (frameOverlayAsset != null)
            Positioned.fill(
              child: IgnorePointer(
                child: Image.asset(
                  frameOverlayAsset!,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.high,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
