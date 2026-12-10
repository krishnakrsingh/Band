/// Shared presentation helpers. No value is invented: missing or non-positive
/// readings render [kNoData]; real values are only rounded for display.
library;

const String kNoData = '—';

String numOrDash(num value) => value > 0 ? '${value.round()}' : kNoData;

String hm(int hour, int minute) =>
    '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

String minutesLabel(int minutes) =>
    '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';

String shortMinutesLabel(int minutes) {
  if (minutes <= 0) return '0m';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return h > 0 ? '${h}h ${m}m' : '${m}m';
}

String durationLabel(Duration d) {
  final hours = d.inHours;
  final minutes = d.inMinutes.remainder(60);
  final seconds = d.inSeconds.remainder(60);
  if (hours > 0) {
    return '${hours}h ${minutes.toString().padLeft(2, '0')}m '
        '${seconds.toString().padLeft(2, '0')}s';
  }
  return '${minutes.toString().padLeft(2, '0')}m '
      '${seconds.toString().padLeft(2, '0')}s';
}

const List<String> weekdayInitials = <String>[
  'M',
  'T',
  'W',
  'T',
  'F',
  'S',
  'S'
];
const List<String> weekdayShortNames = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];
const List<String> monthShortNames = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// Human date for headers: `Thu, Dec 10`. No locale machinery needed; the app
/// is English-only today.
String friendlyDate(DateTime d) =>
    '${weekdayShortNames[d.weekday - 1]}, ${monthShortNames[d.month - 1]} ${d.day}';

String dayInitial(DateTime d) => weekdayInitials[d.weekday - 1];

String shortDate(DateTime d) => '${d.month}/${d.day}';

String relativeAgo(
  DateTime? time, {
  String never = 'Never',
  String justNow = 'Just now',
}) {
  if (time == null) return never;
  final minutes = DateTime.now().difference(time).inMinutes;
  if (minutes < 1) return justNow;
  if (minutes < 60) return '$minutes min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return '$hours h ago';
  return '${hours ~/ 24} d ago';
}

String relativeSynced(DateTime? time) {
  if (time == null) return 'Never synced';
  final minutes = DateTime.now().difference(time).inMinutes;
  if (minutes < 1) return 'Synced just now';
  if (minutes < 60) return 'Synced $minutes min ago';
  final hours = minutes ~/ 60;
  if (hours < 24) return 'Synced $hours h ago';
  return 'Synced ${hours ~/ 24} d ago';
}
