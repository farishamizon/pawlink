import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlink/theme/pawlink_style.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return first > second
      ? (first + .05) / (second + .05)
      : (second + .05) / (first + .05);
}

void main() {
  test('brand, navigation and security status text satisfy AA contrast', () {
    for (final (foreground, background) in const [
      (PawLinkStyle.midnight, PawLinkStyle.butter),
      (PawLinkStyle.butter, PawLinkStyle.midnight),
      (PawLinkStyle.ivory, PawLinkStyle.midnight),
      (PawLinkStyle.primaryText, PawLinkStyle.ivory),
      (PawLinkStyle.secondaryText, PawLinkStyle.ivory),
      (PawLinkStyle.secondaryText, PawLinkStyle.card),
      (PawLinkStyle.secondaryText, PawLinkStyle.mist),
      (PawLinkStyle.warning, PawLinkStyle.coral),
      (PawLinkStyle.success, PawLinkStyle.successSurface),
    ]) {
      expect(_contrast(foreground, background), greaterThanOrEqualTo(4.5));
    }
  });
}
