import 'package:flutter/material.dart';

import '../firebase_environment.dart';
import '../theme/pawlink_style.dart';

class PetPortrait extends StatelessWidget {
  const PetPortrait({
    super.key,
    required this.photoUrl,
    required this.size,
    this.background = PawLinkStyle.mist,
    this.iconColor = PawLinkStyle.midnight,
    this.iconSize,
  });

  final String photoUrl;
  final double size;
  final Color background;
  final Color iconColor;
  final double? iconSize;

  @override
  Widget build(BuildContext context) {
    final url = petPhotoUrl(photoUrl);
    final fallback = Center(
      child: Icon(Icons.pets, color: iconColor, size: iconSize ?? size / 2),
    );
    return SizedBox.square(
      dimension: size,
      child: ClipOval(
        child: ColoredBox(
          color: background,
          child: url.isEmpty
              ? fallback
              : Image.network(
                  url,
                  fit: BoxFit.cover,
                  semanticLabel: 'Pet profile photo',
                  frameBuilder: (_, child, frame, synchronous) =>
                      synchronous || frame != null ? child : fallback,
                  errorBuilder: (_, _, _) => fallback,
                ),
        ),
      ),
    );
  }
}
