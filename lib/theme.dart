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
  static Color background(BuildContext c) => CupertinoDynamicColor.resolve(
      CupertinoColors.systemBackground, c);
  static Color card(BuildContext c) => CupertinoDynamicColor.resolve(
      CupertinoColors.secondarySystemGroupedBackground, c);
  static Color elevated(BuildContext c) => CupertinoDynamicColor.resolve(
      CupertinoColors.systemBackground, c);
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

  // Soft washes for Health-style pinned cards.
  static Color blueWash(BuildContext c) => adaptive(c, const Color(0xFFEAF2FE), const Color(0xFF10233B));
  static Color redWash(BuildContext c) => adaptive(c, const Color(0xFFFDECEA), const Color(0xFF3A1D1B));
  static Color greenWash(BuildContext c) => adaptive(c, const Color(0xFFE7F7EB), const Color(0xFF13301D));
  static Color indigoWash(BuildContext c) => adaptive(c, const Color(0xFFEEEDFB), const Color(0xFF211F40));
  static Color orangeWash(BuildContext c) => adaptive(c, const Color(0xFFFFF2E0), const Color(0xFF3A2B14));
  static Color purpleWash(BuildContext c) => adaptive(c, const Color(0xFFF5EAFA), const Color(0xFF341C3B));

  // Translucent navigation chrome.
  static Color bar(BuildContext c) => adaptive(
      c, const Color(0xFFFFFFFF), const Color(0xFF000000));
  static Color floatingBar(BuildContext c) => adaptive(
      c, const Color(0xD9FFFFFF), const Color(0xE22C2C2E));
}

class IosType {
  static const TextStyle largeTitle = TextStyle(
      fontFamily: kFont, fontSize: 34, fontWeight: FontWeight.w400,
      height: 41 / 34, letterSpacing: -0.6);
  static const TextStyle title1 = TextStyle(
      fontFamily: kFont, fontSize: 28, fontWeight: FontWeight.w400,
      height: 34 / 28, letterSpacing: -0.5);
  static const TextStyle title2 = TextStyle(
      fontFamily: kFont, fontSize: 22, fontWeight: FontWeight.w400,
      height: 28 / 22, letterSpacing: -0.35);
  static const TextStyle title3 = TextStyle(
      fontFamily: kFont, fontSize: 20, fontWeight: FontWeight.w600,
      height: 25 / 20, letterSpacing: -0.4);
  static const TextStyle headline = TextStyle(
      fontFamily: kFont, fontSize: 17, fontWeight: FontWeight.w600,
      height: 22 / 17, letterSpacing: -0.2);
  static const TextStyle body = TextStyle(
      fontFamily: kFont, fontSize: 17, fontWeight: FontWeight.w400,
      height: 24 / 17, letterSpacing: -0.15);
  static const TextStyle subhead = TextStyle(
      fontFamily: kFont, fontSize: 15, fontWeight: FontWeight.w400,
      height: 20 / 15, letterSpacing: -0.05);
  static const TextStyle footnote = TextStyle(
      fontFamily: kFont, fontSize: 13, fontWeight: FontWeight.w400,
      height: 18 / 13, letterSpacing: 0);
  static const TextStyle caption = TextStyle(
      fontFamily: kFont, fontSize: 11, fontWeight: FontWeight.w400,
      height: 14 / 11, letterSpacing: 0.05);

  /// Compact data figure — Apple Health uses 28–34pt, not huge display numerals.
  static const TextStyle metric = TextStyle(
      fontFamily: kFont, fontSize: 32, fontWeight: FontWeight.w400,
      height: 36 / 32, letterSpacing: -0.8,
      fontFeatures: [FontFeature.tabularFigures()]);
  static const TextStyle metricSmall = TextStyle(
      fontFamily: kFont, fontSize: 24, fontWeight: FontWeight.w500,
      height: 28 / 24, letterSpacing: -0.5,
      fontFeatures: [FontFeature.tabularFigures()]);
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
