import 'package:flutter/material.dart';

/// Shared bright visual system for every authenticated and unauthenticated screen.
class ZoonlTheme {
  ZoonlTheme._();

  static const Color background = Color(0xFFF7F2FF);
  static const Color backgroundRaised = Color(0xFFEDE6FF);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceRaised = Color(0xFFE4F8FF);
  static const Color border = Color(0xFFDCCFF4);
  static const Color champagne = Color(0xFF8B5CF6);
  static const Color champagneLight = Color(0xFFB794F6);
  static const Color teal = Color(0xFF35C6D0);
  static const Color textPrimary = Color(0xFF30264A);
  static const Color textSecondary = Color(0xFF766F91);
  static const Color danger = Color(0xFFEA5D91);

  // Kept under the existing getter name to avoid changing every app entry point.
  static ThemeData get dark {
    const ColorScheme scheme = ColorScheme.light(
      primary: champagne,
      onPrimary: Colors.white,
      secondary: teal,
      onSecondary: Colors.white,
      surface: surface,
      onSurface: textPrimary,
      error: danger,
      onError: Colors.white,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      colorScheme: scheme,
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: background,
      dividerColor: border,
      primaryColor: champagne,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        foregroundColor: textPrimary,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w800,
          letterSpacing: .65,
        ),
        iconTheme: IconThemeData(color: champagne),
      ),
      textTheme: ThemeData.light().textTheme.apply(
        bodyColor: textPrimary,
        displayColor: textPrimary,
      ).copyWith(
        titleLarge: const TextStyle(
          color: textPrimary,
          fontSize: 24,
          fontWeight: FontWeight.w900,
          letterSpacing: .35,
        ),
        titleMedium: const TextStyle(
          color: textPrimary,
          fontSize: 17,
          fontWeight: FontWeight.w800,
          letterSpacing: .2,
        ),
        bodyMedium: const TextStyle(
          color: textSecondary,
          height: 1.5,
          fontSize: 13,
          letterSpacing: .15,
        ),
        labelLarge: const TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: .45,
        ),
        titleSmall: const TextStyle(
          color: textPrimary,
          fontWeight: FontWeight.w800,
          letterSpacing: .35,
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xEFFFFFFF),
        labelStyle: const TextStyle(color: textSecondary),
        hintStyle: const TextStyle(color: textSecondary),
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: border, width: 1.2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: champagne, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: teal,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          textStyle: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: .25),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          minimumSize: const Size(48, 48),
          side: const BorderSide(color: border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: Color(0xFF554477),
        contentTextStyle: TextStyle(color: Colors.white),
        behavior: SnackBarBehavior.floating,
      ),
      bottomNavigationBarTheme: const BottomNavigationBarThemeData(
        backgroundColor: Colors.white,
        selectedItemColor: champagne,
        unselectedItemColor: textSecondary,
        type: BottomNavigationBarType.fixed,
      ),
    );
  }
}


enum ZoonlCurrencyKind { coins, diamonds }

/// The shared 3D currency artwork used wherever ZOONL balances are shown.
class ZoonlCurrencyIcon extends StatelessWidget {
  final ZoonlCurrencyKind kind;
  final double size;
  const ZoonlCurrencyIcon({super.key, required this.kind, this.size = 28});

  String get _asset => kind == ZoonlCurrencyKind.coins
      ? 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796822784488.png'
      : 'https://ewzdhminqdldilydrpmk.supabase.co/storage/v1/object/public/zoonl-live-cosmetics/3D%20home%20design%20all%20folder/1796822950882.png';

  @override
  Widget build(BuildContext context) => Image.network(
        _asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        errorBuilder: (_, __, ___) => Icon(
          kind == ZoonlCurrencyKind.coins ? Icons.monetization_on_rounded : Icons.diamond_rounded,
          size: size * .82,
          color: kind == ZoonlCurrencyKind.coins ? const Color(0xFFFFC94A) : const Color(0xFF67D7FF),
        ),
      );
}
