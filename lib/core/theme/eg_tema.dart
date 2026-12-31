import 'package:flutter/material.dart';

/// EG Çoklu Platform Tasarım Sistemi (`eg-tasarim/v3`).
///
/// Tek doğru kaynak: `Tasarım ve Renk Skill/design-tokens.json` ve `EG-Tasarim-Studyosu.html`.
/// Tüm renk paletleri, köşe yarıçapları, boşluk ölçeği ve tipografi basamakları
/// yalnızca bu sınıftan okunur; bileşenlere ham HEX veya keyfi yarıçap yazılmaz.
class EgBosluk {
  static const double x1 = 4.0;
  static const double x2 = 8.0;
  static const double x3 = 12.0;
  static const double x4 = 16.0;
  static const double x6 = 24.0;
  static const double x8 = 32.0;
  static const double x12 = 48.0;
}

class EgYaricap {
  static const double kucuk = 6.0; // rs: buton, girdi
  static const double orta = 10.0; // rm: kart, panel
  static const double buyuk = 14.0; // rl: modal, alt sayfa
}

class EgSure {
  static const Duration hizli = Duration(milliseconds: 110);
  static const Duration normal = Duration(milliseconds: 180);
}

/// EG Tasarım ve Renk Skill resmi renk paletleri (her biri WCAG AA/AAA Koyu + Açık çiftli).
enum EgPaletteId {
  obsidyenKehribar,
  isvicreVermilion,
  nordikTurkuaz,
  ormanTopo;

  String get displayNameTr => switch (this) {
        EgPaletteId.obsidyenKehribar => 'Obsidyen & Kehribar',
        EgPaletteId.isvicreVermilion => 'İsviçre & Vermilion',
        EgPaletteId.nordikTurkuaz => 'Nordik Kayrak & Petrol',
        EgPaletteId.ormanTopo => 'Orman Topo & Kum',
      };

  String get displayNameEn => switch (this) {
        EgPaletteId.obsidyenKehribar => 'Obsidian & Amber',
        EgPaletteId.isvicreVermilion => 'Swiss & Vermilion',
        EgPaletteId.nordikTurkuaz => 'Nordic Slate & Teal',
        EgPaletteId.ormanTopo => 'Forest Topo & Sand',
      };

  String get subtitleTr => switch (this) {
        EgPaletteId.obsidyenKehribar => 'Endüstriyel stüdyo, sıcak kâğıt',
        EgPaletteId.isvicreVermilion => 'Editoryal ızgara, yüksek kontrast',
        EgPaletteId.nordikTurkuaz => 'Mühendislik, sakin teknik',
        EgPaletteId.ormanTopo => 'Harita, saha ve belge araçları',
      };

  String get subtitleEn => switch (this) {
        EgPaletteId.obsidyenKehribar => 'Industrial studio, warm paper',
        EgPaletteId.isvicreVermilion => 'Editorial grid, high contrast',
        EgPaletteId.nordikTurkuaz => 'Engineering, calm technical',
        EgPaletteId.ormanTopo => 'Mapping, field & surveying',
      };

  EgRenkler colorsFor(Brightness brightness) =>
      EgRenkler.forPalette(this, brightness);
}

/// Anlamsal renk tokenları (EG Tasarım ve Renk Skill'den 4 resmi palet × Koyu/Açık).
@immutable
class EgRenkler extends ThemeExtension<EgRenkler> {
  final Color accent;
  final Color accentText;
  final Color secondary;
  final Color bg;
  final Color surface;
  final Color raised;
  final Color field;
  final Color text;
  final Color text2;
  final Color muted;
  final Color border;
  final Color borderControl;
  final Color focus;
  final Color onAccent;
  final Color ok;
  final Color warn;
  final Color danger;
  final Color dangerFill;
  final Color onDanger;
  final Color info;

  const EgRenkler({
    required this.accent,
    required this.accentText,
    required this.secondary,
    required this.bg,
    required this.surface,
    required this.raised,
    required this.field,
    required this.text,
    required this.text2,
    required this.muted,
    required this.border,
    required this.borderControl,
    required this.focus,
    required this.onAccent,
    required this.ok,
    required this.warn,
    required this.danger,
    required this.dangerFill,
    required this.onDanger,
    required this.info,
  });

  // ==================== 1. OBSİDYEN & KEHRİBAR ====================

  static const EgRenkler dark = EgRenkler(
    accent: Color(0xFFD97724),
    accentText: Color(0xFFF09C52),
    secondary: Color(0xFF7D8FA3),
    bg: Color(0xFF0C0D0F),
    surface: Color(0xFF131519),
    raised: Color(0xFF1B1E24),
    field: Color(0xFF090A0C),
    text: Color(0xFFF2F1ED),
    text2: Color(0xFFA6A8AD),
    muted: Color(0xFF828691),
    border: Color(0xFF24272F),
    borderControl: Color(0xFF626775),
    focus: Color(0xFFF09C52),
    onAccent: Color(0xFF0C0D0F),
    ok: Color(0xFF3FB67D),
    warn: Color(0xFFE5A93C),
    danger: Color(0xFFE55D50),
    dangerFill: Color(0xFFC63B2F),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF5FA3D4),
  );

  static const EgRenkler light = EgRenkler(
    accent: Color(0xFFB8560B),
    accentText: Color(0xFF9C4606),
    secondary: Color(0xFF4F6275),
    bg: Color(0xFFF6F5F0),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFEFEDE6),
    field: Color(0xFFFBFAF7),
    text: Color(0xFF171614),
    text2: Color(0xFF4D4B46),
    muted: Color(0xFF6E6B64),
    border: Color(0xFFE3E0D7),
    borderControl: Color(0xFF8C887E),
    focus: Color(0xFFB8560B),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF167549),
    warn: Color(0xFF925800),
    danger: Color(0xFFBF3428),
    dangerFill: Color(0xFFBF3428),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1D5F9C),
  );

  // ==================== 2. İSVİÇRE & VERMİLİON ====================

  static const EgRenkler isvicreDark = EgRenkler(
    accent: Color(0xFFDC3D24),
    accentText: Color(0xFFF4735E),
    secondary: Color(0xFF8A949E),
    bg: Color(0xFF101113),
    surface: Color(0xFF17191C),
    raised: Color(0xFF202328),
    field: Color(0xFF0B0C0E),
    text: Color(0xFFF4F3EF),
    text2: Color(0xFFABAFB7),
    muted: Color(0xFF878C96),
    border: Color(0xFF292C33),
    borderControl: Color(0xFF676C78),
    focus: Color(0xFFF4735E),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF40B87D),
    warn: Color(0xFFE0A83A),
    danger: Color(0xFFF06558),
    dangerFill: Color(0xFFC93628),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF62A3D9),
  );

  static const EgRenkler isvicreLight = EgRenkler(
    accent: Color(0xFFC42B1C),
    accentText: Color(0xFFB02416),
    secondary: Color(0xFF525D68),
    bg: Color(0xFFF7F6F2),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFF0EEE8),
    field: Color(0xFFFFFFFF),
    text: Color(0xFF141413),
    text2: Color(0xFF494946),
    muted: Color(0xFF6B6A65),
    border: Color(0xFFE2DFD6),
    borderControl: Color(0xFF87847B),
    focus: Color(0xFFC42B1C),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF157547),
    warn: Color(0xFF8F5700),
    danger: Color(0xFFB8281C),
    dangerFill: Color(0xFFB8281C),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1A5D96),
  );

  // ==================== 3. NORDİK KAYRAK & PETROL ====================

  static const EgRenkler nordikDark = EgRenkler(
    accent: Color(0xFF0B7A85),
    accentText: Color(0xFF5CC4CF),
    secondary: Color(0xFF7FA0B5),
    bg: Color(0xFF0F1012),
    surface: Color(0xFF16171A),
    raised: Color(0xFF1C1D21),
    field: Color(0xFF111214),
    text: Color(0xFFECECEF),
    text2: Color(0xFFA9ADB4),
    muted: Color(0xFF8B9098),
    border: Color(0xFF2A2C31),
    borderControl: Color(0xFF6B7078),
    focus: Color(0xFF5CC4CF),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF4FB985),
    warn: Color(0xFFD8A54A),
    danger: Color(0xFFEC6F60),
    dangerFill: Color(0xFFC9372C),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF6AAED6),
  );

  static const EgRenkler nordikLight = EgRenkler(
    accent: Color(0xFF0A6D78),
    accentText: Color(0xFF0A6D78),
    secondary: Color(0xFF4F6F86),
    bg: Color(0xFFF4F5F7),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFEEF0F3),
    field: Color(0xFFFFFFFF),
    text: Color(0xFF16181C),
    text2: Color(0xFF4A4F57),
    muted: Color(0xFF626872),
    border: Color(0xFFE2E4E8),
    borderControl: Color(0xFF80868F),
    focus: Color(0xFF0A6D78),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF17784A),
    warn: Color(0xFF8F5600),
    danger: Color(0xFFC2352A),
    dangerFill: Color(0xFFC2352A),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1F63A3),
  );

  // ==================== 4. ORMAN TOPO & KUM ====================

  static const EgRenkler ormanDark = EgRenkler(
    accent: Color(0xFF2E8B57),
    accentText: Color(0xFF63C78E),
    secondary: Color(0xFFB59F7D),
    bg: Color(0xFF0E110F),
    surface: Color(0xFF151A17),
    raised: Color(0xFF1D2420),
    field: Color(0xFF0A0D0B),
    text: Color(0xFFEFF2EE),
    text2: Color(0xFFA6B0A8),
    muted: Color(0xFF828D85),
    border: Color(0xFF27302A),
    borderControl: Color(0xFF627067),
    focus: Color(0xFF63C78E),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF52C484),
    warn: Color(0xFFDEB049),
    danger: Color(0xFFE8685A),
    dangerFill: Color(0xFFC2392D),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF65A8D4),
  );

  static const EgRenkler ormanLight = EgRenkler(
    accent: Color(0xFF1E6B43),
    accentText: Color(0xFF195C39),
    secondary: Color(0xFF7C694D),
    bg: Color(0xFFF5F4EE),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFEDEAE0),
    field: Color(0xFFFAF9F5),
    text: Color(0xFF161A17),
    text2: Color(0xFF485049),
    muted: Color(0xFF666F68),
    border: Color(0xFFDFDCD0),
    borderControl: Color(0xFF858A7F),
    focus: Color(0xFF1E6B43),
    onAccent: Color(0xFFFFFFFF),
    ok: Color(0xFF196E43),
    warn: Color(0xFF8C5800),
    danger: Color(0xFFBD3528),
    dangerFill: Color(0xFFBD3528),
    onDanger: Color(0xFFFFFFFF),
    info: Color(0xFF1C6096),
  );

  static EgRenkler forPalette(EgPaletteId palette, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    return switch (palette) {
      EgPaletteId.obsidyenKehribar => isDark ? dark : light,
      EgPaletteId.isvicreVermilion => isDark ? isvicreDark : isvicreLight,
      EgPaletteId.nordikTurkuaz => isDark ? nordikDark : nordikLight,
      EgPaletteId.ormanTopo => isDark ? ormanDark : ormanLight,
    };
  }

  static EgRenkler of(BuildContext context) {
    return Theme.of(context).extension<EgRenkler>() ?? EgRenkler.dark;
  }

  @override
  EgRenkler copyWith({
    Color? accent,
    Color? accentText,
    Color? secondary,
    Color? bg,
    Color? surface,
    Color? raised,
    Color? field,
    Color? text,
    Color? text2,
    Color? muted,
    Color? border,
    Color? borderControl,
    Color? focus,
    Color? onAccent,
    Color? ok,
    Color? warn,
    Color? danger,
    Color? dangerFill,
    Color? onDanger,
    Color? info,
  }) {
    return EgRenkler(
      accent: accent ?? this.accent,
      accentText: accentText ?? this.accentText,
      secondary: secondary ?? this.secondary,
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      raised: raised ?? this.raised,
      field: field ?? this.field,
      text: text ?? this.text,
      text2: text2 ?? this.text2,
      muted: muted ?? this.muted,
      border: border ?? this.border,
      borderControl: borderControl ?? this.borderControl,
      focus: focus ?? this.focus,
      onAccent: onAccent ?? this.onAccent,
      ok: ok ?? this.ok,
      warn: warn ?? this.warn,
      danger: danger ?? this.danger,
      dangerFill: dangerFill ?? this.dangerFill,
      onDanger: onDanger ?? this.onDanger,
      info: info ?? this.info,
    );
  }

  @override
  EgRenkler lerp(ThemeExtension<EgRenkler>? other, double t) {
    if (other is! EgRenkler) return this;
    return EgRenkler(
      accent: Color.lerp(accent, other.accent, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      bg: Color.lerp(bg, other.bg, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      raised: Color.lerp(raised, other.raised, t)!,
      field: Color.lerp(field, other.field, t)!,
      text: Color.lerp(text, other.text, t)!,
      text2: Color.lerp(text2, other.text2, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      border: Color.lerp(border, other.border, t)!,
      borderControl: Color.lerp(borderControl, other.borderControl, t)!,
      focus: Color.lerp(focus, other.focus, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      ok: Color.lerp(ok, other.ok, t)!,
      warn: Color.lerp(warn, other.warn, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerFill: Color.lerp(dangerFill, other.dangerFill, t)!,
      onDanger: Color.lerp(onDanger, other.onDanger, t)!,
      info: Color.lerp(info, other.info, t)!,
    );
  }
}

/// EG Tema üreticisi (4 Renk Paleti × Koyu & Açık Tema, 1px saç çizgili yüzey hiyerarşisi).
class EgTema {
  static ThemeData build(
    Brightness brightness, {
    EgPaletteId palette = EgPaletteId.obsidyenKehribar,
  }) {
    final r = EgRenkler.forPalette(palette, brightness);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: r.accent,
      onPrimary: r.onAccent,
      secondary: r.secondary,
      onSecondary: r.onAccent,
      error: r.danger,
      onError: r.onDanger,
      surface: r.surface,
      onSurface: r.text,
      outline: r.border,
      outlineVariant: r.borderControl,
    );

    const tabularFeatures = [FontFeature.tabularFigures()];

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: r.bg,
      extensions: [r],
      dividerTheme: DividerThemeData(
        color: r.border,
        thickness: 1,
        space: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: r.bg,
        foregroundColor: r.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          color: r.text,
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.25,
        ),
        shape: Border(bottom: BorderSide(color: r.border, width: 1)),
      ),
      textTheme: TextTheme(
        headlineMedium: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
          color: r.text,
          fontFeatures: tabularFeatures,
        ),
        titleLarge: TextStyle(
          fontSize: 20,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
          color: r.text,
          fontFeatures: tabularFeatures,
        ),
        titleMedium: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: r.text,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          height: 1.5,
          fontWeight: FontWeight.w400,
          color: r.text,
        ),
        bodySmall: TextStyle(
          fontSize: 13,
          height: 1.45,
          color: r.text2,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w500,
          color: r.muted,
          fontFeatures: tabularFeatures,
        ),
      ),
      cardTheme: CardThemeData(
        color: r.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EgYaricap.orta),
          side: BorderSide(color: r.border, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: r.field,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: EgBosluk.x3,
          vertical: EgBosluk.x3,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          borderSide: BorderSide(color: r.borderControl, width: 1),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          borderSide: BorderSide(color: r.borderControl, width: 1),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          borderSide: BorderSide(color: r.focus, width: 1.8),
        ),
        labelStyle: TextStyle(color: r.text2, fontSize: 13),
        hintStyle: TextStyle(color: r.muted, fontSize: 13),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: r.accent,
          foregroundColor: r.onAccent,
          elevation: 0,
          minimumSize: const Size(44, 46),
          padding: const EdgeInsets.symmetric(
            horizontal: EgBosluk.x4,
            vertical: EgBosluk.x3,
          ),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: r.text,
          minimumSize: const Size(44, 46),
          padding: const EdgeInsets.symmetric(
            horizontal: EgBosluk.x4,
            vertical: EgBosluk.x3,
          ),
          side: BorderSide(color: r.borderControl, width: 1),
          textStyle: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w500,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: r.accentText,
          minimumSize: const Size(44, 44),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: r.surface,
        surfaceTintColor: Colors.transparent,
        indicatorColor: r.accent.withValues(alpha: 0.16),
        height: 64,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 12,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? r.accentText : r.text2,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: selected ? r.accentText : r.text2,
          );
        }),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: r.raised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EgYaricap.buyuk),
          side: BorderSide(color: r.border, width: 1),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: r.raised,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(EgYaricap.buyuk),
          ),
          side: BorderSide(color: r.border, width: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: r.raised,
        contentTextStyle: TextStyle(color: r.text, fontSize: 13),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EgYaricap.kucuk),
          side: BorderSide(color: r.borderControl, width: 1),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }
}
