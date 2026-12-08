import 'package:flutter/material.dart';

/// Warna dan ukuran dari web Raiku (`raiku/web/static/app.css`, branch Steven).
/// Gaya "buku besar": kertas krem, kartu putih bergaris hitam 1px, tanpa bayangan,
/// sudut 4px, label mono huruf besar, satu warna aksi (coklat; web memakai kobalt).
abstract final class Raiku {
  static const paper = Color(0xFFF4F3EF);
  static const surface = Color(0xFFFFFFFF);
  static const ink = Color(0xFF111111);
  static const muted = Color(0xFF52525B);
  static const border = Color(0xFF18181B);

  /// Isi tombol/kotak utama: coklat muda. Web memakai kobalt #0047FF.
  /// Teks di atasnya hitam ([onAccent]); putih hanya 2,4:1, tidak terbaca.
  static const accent = Color(0xFFC7A07A);
  static const onAccent = ink;

  /// Coklat tua untuk teks dan garis berwarna di atas kertas/putih
  /// (tab aktif, fokus). [accent] terlalu pucat di sana (2,2:1).
  static const accentDeep = Color(0xFF7A4A24);
  static const ok = Color(0xFF047857);
  static const signal = Color(0xFFFACC15);
  static const bad = Color(0xFF93000B);
  static const badBg = Color(0xFFFFEDEA);
  static const disabled = Color(0xFFE4E3DE);

  static const radius = BorderRadius.all(Radius.circular(4));
  static const line = BorderSide(color: border);

  static const display = 'SpaceGrotesk';
  static const mono = 'IBMPlexMono';

  /// Label kecil mono huruf besar (nav, label form, kepala tabel, stempel).
  static TextStyle label({
    Color color = ink,
    double size = 12,
    FontWeight weight = FontWeight.w600,
  }) => TextStyle(
    fontFamily: mono,
    fontSize: size,
    fontWeight: weight,
    color: color,
    letterSpacing: 0.3,
    height: 1.4,
  );

  /// Angka/jam: mono dengan lebar digit tetap.
  static const number = TextStyle(
    fontFamily: mono,
    fontWeight: FontWeight.w500,
    fontSize: 13,
    fontFeatures: [FontFeature.tabularFigures()],
  );

  /// Kotak bergaris standar (padanan `.card`).
  static BoxDecoration box({
    Color color = surface,
    Color borderColor = border,
  }) => BoxDecoration(
    color: color,
    borderRadius: radius,
    border: Border.all(color: borderColor),
  );
}

class AppTheme {
  const AppTheme._();

  static ThemeData light() {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: Raiku.accentDeep,
      onPrimary: Colors.white,
      secondary: Raiku.ink,
      onSecondary: Colors.white,
      tertiary: Raiku.signal,
      onTertiary: Raiku.ink,
      error: Raiku.bad,
      onError: Colors.white,
      errorContainer: Raiku.badBg,
      onErrorContainer: Raiku.bad,
      surface: Raiku.surface,
      onSurface: Raiku.ink,
      onSurfaceVariant: Raiku.muted,
      outline: Raiku.border,
      outlineVariant: Raiku.border,
      surfaceContainerLowest: Raiku.surface,
      surfaceContainerLow: Raiku.surface,
      surfaceContainer: Raiku.paper,
      surfaceContainerHigh: Raiku.paper,
      surfaceContainerHighest: Raiku.disabled,
    );

    const shape = RoundedRectangleBorder(
      borderRadius: Raiku.radius,
      side: Raiku.line,
    );
    const buttonText = TextStyle(
      fontFamily: Raiku.display,
      fontWeight: FontWeight.w700,
      fontSize: 15,
    );
    const minButton = Size(64, 48);

    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: Raiku.display,
    );
    final text = base.textTheme
        .apply(bodyColor: Raiku.ink, displayColor: Raiku.ink)
        .copyWith(
          headlineLarge: const TextStyle(
            fontFamily: Raiku.display,
            color: Raiku.ink,
            fontSize: 34,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.7,
            height: 1.15,
          ),
          headlineMedium: const TextStyle(
            fontFamily: Raiku.display,
            color: Raiku.ink,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
            height: 1.15,
          ),
          headlineSmall: const TextStyle(
            fontFamily: Raiku.display,
            color: Raiku.ink,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            height: 1.2,
          ),
          titleLarge: const TextStyle(
            fontFamily: Raiku.display,
            color: Raiku.ink,
            fontSize: 18,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.2,
          ),
          titleMedium: const TextStyle(
            fontFamily: Raiku.display,
            color: Raiku.ink,
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.15,
          ),
          bodyLarge: const TextStyle(
            fontFamily: Raiku.display,
            color: Raiku.ink,
            fontSize: 15,
            height: 1.55,
          ),
          bodyMedium: const TextStyle(
            fontFamily: Raiku.display,
            fontSize: 14,
            height: 1.5,
            color: Raiku.muted,
          ),
          labelLarge: Raiku.label(size: 13, weight: FontWeight.w500),
          labelMedium: Raiku.label(),
          labelSmall: Raiku.label(
            size: 11,
            color: Raiku.muted,
            weight: FontWeight.w500,
          ),
        );

    return base.copyWith(
      scaffoldBackgroundColor: Raiku.paper,
      textTheme: text,
      splashFactory: NoSplash.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: Raiku.paper,
        foregroundColor: Raiku.ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        shape: Border(bottom: Raiku.line),
        titleTextStyle: TextStyle(
          fontFamily: Raiku.display,
          fontWeight: FontWeight.w700,
          fontSize: 18,
          color: Raiku.ink,
          letterSpacing: -0.2,
        ),
      ),
      tabBarTheme: TabBarThemeData(
        labelColor: Raiku.accentDeep,
        unselectedLabelColor: Raiku.ink,
        labelStyle: Raiku.label(size: 13),
        unselectedLabelStyle: Raiku.label(size: 13, weight: FontWeight.w500),
        indicatorColor: Raiku.accentDeep,
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        overlayColor: const WidgetStatePropertyAll(Raiku.surface),
      ),
      cardTheme: const CardThemeData(
        color: Raiku.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.only(bottom: 12),
        shape: shape,
      ),
      dividerTheme: const DividerThemeData(
        color: Raiku.border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Raiku.surface,
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 14,
        ),
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: Raiku.label(),
        floatingLabelStyle: Raiku.label(),
        helperStyle: const TextStyle(fontSize: 13, color: Raiku.muted),
        errorStyle: const TextStyle(
          fontSize: 13,
          color: Raiku.bad,
          fontWeight: FontWeight.w500,
        ),
        border: const OutlineInputBorder(
          borderRadius: Raiku.radius,
          borderSide: Raiku.line,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: Raiku.radius,
          borderSide: Raiku.line,
        ),
        focusedBorder: const OutlineInputBorder(
          borderRadius: Raiku.radius,
          borderSide: BorderSide(color: Raiku.accentDeep, width: 2),
        ),
        errorBorder: const OutlineInputBorder(
          borderRadius: Raiku.radius,
          borderSide: BorderSide(color: Raiku.bad),
        ),
        focusedErrorBorder: const OutlineInputBorder(
          borderRadius: Raiku.radius,
          borderSide: BorderSide(color: Raiku.bad, width: 2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(minButton),
          textStyle: const WidgetStatePropertyAll(buttonText),
          shape: const WidgetStatePropertyAll(shape),
          elevation: const WidgetStatePropertyAll(0),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          backgroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.disabled)) return Raiku.disabled;
            if (s.contains(WidgetState.pressed)) return Raiku.ink;
            return Raiku.accent;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.disabled)) return Raiku.muted;
            if (s.contains(WidgetState.pressed)) return Colors.white;
            return Raiku.onAccent;
          }),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          minimumSize: const WidgetStatePropertyAll(minButton),
          textStyle: const WidgetStatePropertyAll(buttonText),
          shape: const WidgetStatePropertyAll(shape),
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          side: const WidgetStatePropertyAll(Raiku.line),
          backgroundColor: WidgetStateProperty.resolveWith((s) {
            if (s.contains(WidgetState.disabled)) return Raiku.disabled;
            if (s.contains(WidgetState.pressed)) return Raiku.paper;
            return Raiku.surface;
          }),
          foregroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled) ? Raiku.muted : Raiku.ink,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: Raiku.accentDeep,
          textStyle: Raiku.label(size: 13),
          shape: const RoundedRectangleBorder(borderRadius: Raiku.radius),
        ),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: Raiku.accent,
        foregroundColor: Raiku.onAccent,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: shape,
        extendedTextStyle: buttonText,
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: const WidgetStatePropertyAll(Raiku.border),
        thumbColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Colors.white : Raiku.ink,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? Raiku.ok : Raiku.paper,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: Raiku.ink,
        contentTextStyle: const TextStyle(
          fontFamily: Raiku.display,
          color: Colors.white,
          fontSize: 14,
        ),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: Raiku.radius),
        elevation: 0,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: Raiku.accentDeep,
      ),
      datePickerTheme: const DatePickerThemeData(
        backgroundColor: Raiku.surface,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: Raiku.surface,
        surfaceTintColor: Colors.transparent,
        shape: shape,
      ),
    );
  }
}
