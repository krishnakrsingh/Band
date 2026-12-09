/// App version shown in Settings.
///
/// Kept in one place so the UI never drifts from the build. Override it at
/// build time with `--dart-define=H59_VERSION=1.2.3`; otherwise it defaults to
/// the pubspec version. Update both when bumping the release.
const String kAppVersion =
    String.fromEnvironment('H59_VERSION', defaultValue: '1.0.0');
