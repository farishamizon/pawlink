import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

abstract final class PawLinkStyle {
  static const midnight = Color(0xFF192538);
  static const butter = Color(0xFFF9DF85);
  static const ivory = Color(0xFFFFFCF3);
  static const mist = Color(0xFFE8EDF4);
  static const card = Color(0xFFFFFFFF);
  static const primaryText = midnight;
  static const secondaryText = Color(0xFF536071);
  static const navigationOverlay = SystemUiOverlayStyle(
    systemNavigationBarColor: midnight,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarDividerColor: midnight,
  );

  // Frozen splash colors until the splash is updated separately.
  static const forest = Color(0xFF28634C);
  static const cream = Color(0xFFFAF7F0);
  static const sage = Color(0xFFDDE9D5);
  static const blue = mist;
  static const apricot = Color(0xFFF8E1BE);
  static const lavender = Color(0xFFE7DEF5);
  static const coral = Color(0xFFF5D4CF);
  static const success = Color(0xFF28634C);
  static const successSurface = Color(0xFFDDE9D5);
  static const warning = Color(0xFF8A352B);
  static const caution = Color(0xFF854600);
  static const outline = Color(0xFFD4DDE9);

  static const gap = 12.0;
  static const inset = 20.0;
  static const radius = 22.0;
  static const cardRadius = BorderRadius.all(Radius.circular(radius));
  static const headline = TextStyle(
    fontSize: 30,
    height: 1.12,
    fontWeight: FontWeight.w800,
    color: Color(0xFF303B35),
  );
  static const appHeadline = TextStyle(
    fontSize: 30,
    height: 1.12,
    fontWeight: FontWeight.w800,
    color: primaryText,
  );
  static const title = TextStyle(
    fontSize: 18,
    fontWeight: FontWeight.w700,
    color: primaryText,
  );
  static const detail = TextStyle(fontSize: 14, color: Color(0xFF505E56));
  static const appDetail = TextStyle(fontSize: 14, color: secondaryText);

  static const plum = Color(0xFF554673);

  static ColorScheme get colors =>
      ColorScheme.fromSeed(seedColor: midnight).copyWith(
        primary: midnight,
        onPrimary: ivory,
        secondary: butter,
        onSecondary: midnight,
        secondaryContainer: butter,
        onSecondaryContainer: midnight,
        surface: ivory,
        surfaceContainerLow: card,
        surfaceContainer: mist,
        onSurface: primaryText,
        onSurfaceVariant: secondaryText,
        outline: outline,
        error: warning,
      );

  static ThemeData get theme {
    const shape = RoundedRectangleBorder(borderRadius: cardRadius);
    const field = OutlineInputBorder(borderRadius: cardRadius);
    final base = ThemeData(useMaterial3: true, colorScheme: colors);
    return base.copyWith(
      scaffoldBackgroundColor: ivory,
      textTheme: base.textTheme.apply(
        bodyColor: primaryText,
        displayColor: primaryText,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: ivory,
        foregroundColor: primaryText,
        titleTextStyle: title,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: const CardThemeData(
        color: card,
        surfaceTintColor: Colors.transparent,
        shape: shape,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: card,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
        border: field,
        enabledBorder: field.copyWith(
          borderSide: const BorderSide(color: outline),
        ),
        focusedBorder: field.copyWith(
          borderSide: const BorderSide(color: midnight, width: 2),
        ),
        errorBorder: field.copyWith(
          borderSide: const BorderSide(color: warning),
        ),
        labelStyle: appDetail,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: midnight,
        indicatorColor: butter,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected) ? midnight : ivory,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => base.textTheme.labelMedium!.copyWith(
            color: states.contains(WidgetState.selected) ? butter : ivory,
          ),
        ),
      ),
      badgeTheme: const BadgeThemeData(
        backgroundColor: warning,
        textColor: ivory,
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(style: primaryButton),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: shape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: shape,
          side: const BorderSide(color: midnight),
        ),
      ),
    );
  }

  static ButtonStyle get primaryButton => ElevatedButton.styleFrom(
    backgroundColor: midnight,
    foregroundColor: ivory,
    minimumSize: const Size(48, 48),
    elevation: 0,
    shape: const RoundedRectangleBorder(borderRadius: cardRadius),
  );
}

/// Keeps form fields and reading surfaces at a practical width on larger screens.
class PawLinkScrollBody extends StatelessWidget {
  const PawLinkScrollBody({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(PawLinkStyle.inset),
    this.maxWidth = 720,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: padding,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: SizedBox(width: double.infinity, child: child),
        ),
      ),
    );
  }
}
