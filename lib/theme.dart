import 'package:flutter/cupertino.dart';

/// Apple-inspired design tokens.
///
/// Typography uses Inter (a close, free analogue of SF Pro) because Flutter's
/// Cupertino widgets fall back to Roboto on Android, which reads noticeably
/// non-Apple. Sizes/weights follow Apple's HIG type ramp exactly.
const String kFont = 'Inter';

Color adaptive(BuildContext context, Color light, Color dark) =>
    CupertinoDynamicColor.resolve(
      CupertinoDynamicColor.withBrightness(color: light, darkColor: dark),
      context,
    );

class IosColor {
  // Semantic surfaces
  static Color background(BuildContext c) =>
      CupertinoDynamicColor.resolve(CupertinoColors.systemBackground, c);
  static Color card(BuildContext c) => CupertinoDynamicColor.resolve(
      CupertinoColors.secondarySystemGroupedBackground, c);
  static Color elevated(BuildContext c) =>
      CupertinoDynamicColor.resolve(CupertinoColors.systemBackground, c);
  static Color fill(BuildContext c) =>
      CupertinoDynamicColor.resolve(CupertinoColors.tertiarySystemFill, c);

  // Semantic labels
  static Color label(BuildContext c) =>
      CupertinoDynamicColor.resolve(CupertinoColors.label, c);
  static Color secondary(BuildContext c) =>
      CupertinoDynamicColor.resolve(CupertinoColors.secondaryLabel, c);
  static Color tertiary(BuildContext c) =>
      CupertinoDynamicColor.resolve(CupertinoColors.tertiaryLabel, c);
  static Color separator(BuildContext c) =>
      CupertinoDynamicColor.resolve(CupertinoColors.separator, c);

  // System tints
  static const Color blue = Color(0xFF007AFF);
  static const Color green = Color(0xFF34C759);
  static const Color red = Color(0xFFFF3B30);
  static const Color orange = Color(0xFFFF9500);
  static const Color indigo = Color(0xFF5856D6);
  static const Color purple = Color(0xFFAF52DE);
  static const Color teal = Color(0xFF30B0C7);
  static const Color gray = Color(0xFF8E8E93);

  /// Tinted fill for secondary buttons; the only wash the icon system keeps.
  static Color blueWash(BuildContext c) =>
      adaptive(c, const Color(0xFFEAF2FE), const Color(0xFF10233B));

  // Translucent navigation chrome.
  static Color bar(BuildContext c) =>
      adaptive(c, const Color(0xFFFFFFFF), const Color(0xFF000000));
  static Color floatingBar(BuildContext c) =>
      adaptive(c, const Color(0xD9FFFFFF), const Color(0xE22C2C2E));
}

class IosType {
  static const TextStyle largeTitle = TextStyle(
      fontFamily: kFont,
      fontSize: 34,
      fontWeight: FontWeight.w400,
      height: 41 / 34,
      letterSpacing: -0.6);
  static const TextStyle title1 = TextStyle(
      fontFamily: kFont,
      fontSize: 28,
      fontWeight: FontWeight.w400,
      height: 34 / 28,
      letterSpacing: -0.5);
  static const TextStyle title2 = TextStyle(
      fontFamily: kFont,
      fontSize: 22,
      fontWeight: FontWeight.w400,
      height: 28 / 22,
      letterSpacing: -0.35);
  static const TextStyle title3 = TextStyle(
      fontFamily: kFont,
      fontSize: 20,
      fontWeight: FontWeight.w600,
      height: 25 / 20,
      letterSpacing: -0.4);
  static const TextStyle headline = TextStyle(
      fontFamily: kFont,
      fontSize: 17,
      fontWeight: FontWeight.w600,
      height: 22 / 17,
      letterSpacing: -0.2);
  static const TextStyle body = TextStyle(
      fontFamily: kFont,
      fontSize: 17,
      fontWeight: FontWeight.w400,
      height: 24 / 17,
      letterSpacing: -0.15);
  static const TextStyle subhead = TextStyle(
      fontFamily: kFont,
      fontSize: 15,
      fontWeight: FontWeight.w400,
      height: 20 / 15,
      letterSpacing: -0.05);
  static const TextStyle footnote = TextStyle(
      fontFamily: kFont,
      fontSize: 13,
      fontWeight: FontWeight.w400,
      height: 18 / 13,
      letterSpacing: 0);
  static const TextStyle caption = TextStyle(
      fontFamily: kFont,
      fontSize: 11,
      fontWeight: FontWeight.w400,
      height: 14 / 11,
      letterSpacing: 0.05);

  /// Compact data figure — Apple Health uses 28–34pt, not huge display numerals.
  static const TextStyle metric = TextStyle(
      fontFamily: kFont,
      fontSize: 32,
      fontWeight: FontWeight.w400,
      height: 36 / 32,
      letterSpacing: -0.8,
      fontFeatures: [FontFeature.tabularFigures()]);
  static const TextStyle metricSmall = TextStyle(
      fontFamily: kFont,
      fontSize: 24,
      fontWeight: FontWeight.w500,
      height: 28 / 24,
      letterSpacing: -0.5,
      fontFeatures: [FontFeature.tabularFigures()]);
}

/// One icon language: neutral by default, with a small set of named metric
/// colours for the glyphs users read at a glance — heart (red), sleep moon
/// (indigo), steps (blue) and battery (charge status). Screens must not
/// hand-pick arbitrary tints; use these tokens (or omit the colour entirely,
/// which resolves to [primary]) and reserve the semantic entries for real
/// status: destructive/error, warning, success, active.
class IosIcon {
  // Sizes (logical px). One size per role, not per screen.
  static const double nav = 21; // tab bar
  static const double row = 21; // settings / list rows, bare glyph
  static const double action = 19; // metric cards, inline actions
  static const double status = 15; // chevrons, small status glyphs
  static const double empty = 26;

  // Semantic colours.
  static Color primary(BuildContext c) => IosColor.label(c);
  static Color secondary(BuildContext c) => IosColor.secondary(c);
  static Color muted(BuildContext c) => IosColor.tertiary(c);

  /// Selected navigation / interactive accent: black, like every button
  /// in the app. Colour is reserved for data and status.
  static Color active(BuildContext c) => IosColor.label(c);

  /// Confirmed success or a genuinely healthy status.
  static Color success(BuildContext c) => IosColor.green;

  /// Warning / attention required.
  static Color warning(BuildContext c) => IosColor.orange;

  /// Destructive action or error.
  static Color destructive(BuildContext c) => IosColor.red;

  // Named metric colours (the four glanceable glyphs).
  static Color heart(BuildContext c) => IosColor.red;
  static Color sleep(BuildContext c) => IosColor.indigo;
  static Color steps(BuildContext c) => IosColor.blue;

  /// Battery glyph colour follows charge, never decoration: green while the
  /// charge is fine, red only at a genuinely low charge (<=20%, where the
  /// surrounding label also says "Low battery"), grey when unknown. No
  /// amber "half" tier — a quarter charge is not a warning worth crying.
  static Color batteryFor(BuildContext c, int pct) => pct <= 0
      ? muted(c)
      : pct <= 20
          ? destructive(c)
          : success(c);
}

class IosSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
}

class IosRadius {
  static const double control = 10;
  static const double card = 12;
  static const double sheet = 14;
  static const double pill = 999;
}

/// The one Cupertino theme. The app shell and visual tests both read this, so
/// a rendered test matches what ships. The brief fixes a light canvas, so the
/// theme stays light regardless of the OS setting.
CupertinoThemeData h59Theme() => CupertinoThemeData(
      brightness: Brightness.light,
      primaryColor: CupertinoColors.black,
      primaryContrastingColor: CupertinoColors.white,
      scaffoldBackgroundColor: CupertinoColors.white,
      textTheme: CupertinoTextThemeData(
        primaryColor: CupertinoColors.black,
        // Without an explicit colour the inherited default is white, which is
        // invisible on the forced-light canvas. All rows that do not set a
        // colour (Settings titles etc.) depend on this.
        textStyle: IosType.body.copyWith(color: CupertinoColors.black),
        actionTextStyle: IosType.body.copyWith(color: CupertinoColors.black),
        navTitleTextStyle: IosType.headline,
        navLargeTitleTextStyle: IosType.largeTitle,
      ),
    );
