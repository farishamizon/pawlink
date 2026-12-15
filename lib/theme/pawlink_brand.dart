import 'package:flutter/material.dart';

import 'pawlink_style.dart';

const pawLinkTagline = 'Smart Care. Safer Together.';

class PawLinkMark extends StatelessWidget {
  const PawLinkMark({super.key, required this.size, this.onTile = false});

  final double size;
  final bool onTile;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    padding: onTile ? EdgeInsets.all(size * .12) : null,
    decoration: onTile
        ? BoxDecoration(
            color: PawLinkStyle.midnight,
            borderRadius: BorderRadius.circular(size * .24),
          )
        : null,
    child: Image.asset(
      'assets/branding/pawlink_mark.png',
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    ),
  );
}

class PawLinkWordmark extends StatelessWidget {
  const PawLinkWordmark({super.key, required this.fontSize});

  final double fontSize;

  @override
  Widget build(BuildContext context) => Text.rich(
    const TextSpan(
      text: 'Paw',
      children: [
        TextSpan(
          text: 'Link',
          style: TextStyle(color: PawLinkStyle.butter),
        ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      color: PawLinkStyle.ivory,
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      letterSpacing: -.4,
      height: 1,
    ),
  );
}
