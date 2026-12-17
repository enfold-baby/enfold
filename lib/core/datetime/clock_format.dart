import 'package:intl/intl.dart';

import '../../l10n/generated/app_localizations.dart';

/// 12-hour AM/PM vs 24-hour clock for log times, pickers, and the visit PDF.
///
/// `locale` is null by default so `DateFormat` uses `Intl.defaultLocale`, which
/// the app sets from the active language. Month and weekday names then follow
/// the UI language instead of always reading English.
abstract final class ClockFormat {
  static String timer(Duration elapsed) {
    String two(int value) => value.toString().padLeft(2, '0');
    final minutes = two(elapsed.inMinutes.remainder(60));
    final seconds = two(elapsed.inSeconds.remainder(60));
    final hours = elapsed.inHours == 0 ? '' : '${elapsed.inHours}:';
    return '$hours$minutes:$seconds';
  }

  static String timedDuration(AppL10n l10n, Duration elapsed) {
    final seconds = elapsed.inSeconds.remainder(60);
    return [
      if (elapsed.inMinutes > 0) shortDuration(l10n, elapsed.inMinutes),
      if (elapsed.inMinutes == 0 || seconds > 0) l10n.elapsedSeconds(seconds),
    ].join(' ');
  }

  static String shortDuration(AppL10n l10n, int minutes) {
    if (minutes < 60) return l10n.elapsedMinutes(minutes);
    final hours = minutes ~/ 60;
    final remainder = minutes % 60;
    if (remainder == 0) return l10n.elapsedHours(hours);
    return l10n.elapsedHoursMinutes(hours, remainder);
  }

  static DateFormat time({
    bool use24Hour = false,
    String? locale,
  }) =>
      DateFormat(use24Hour ? 'HH:mm' : 'h:mm a', locale);

  static String formatTime(
    DateTime value, {
    bool use24Hour = false,
    String? locale,
  }) =>
      time(use24Hour: use24Hour, locale: locale).format(value);

  static String formatDateAndTime(
    DateTime value, {
    bool use24Hour = false,
    String? locale,
  }) {
    final date = DateFormat('MMM d', locale).format(value);
    return '$date · ${formatTime(value, use24Hour: use24Hour, locale: locale)}';
  }

  static String formatWeekdayDateAndTime(
    DateTime value, {
    bool use24Hour = false,
    String? locale,
  }) {
    final date = DateFormat('EEE, MMM d', locale).format(value);
    return '$date · ${formatTime(value, use24Hour: use24Hour, locale: locale)}';
  }

  static String formatLongDateAndTime(
    DateTime value, {
    bool use24Hour = false,
    String? locale,
  }) {
    final date = DateFormat.yMMMd(locale).format(value);
    return '$date · ${formatTime(value, use24Hour: use24Hour, locale: locale)}';
  }
}
