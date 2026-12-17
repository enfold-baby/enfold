import 'package:intl/intl.dart';

import '../../../core/datetime/clock_format.dart';
import '../../../core/units/volume_units.dart';
import '../../../l10n/generated/app_localizations.dart';
import 'awake_window.dart';
import 'care_log_details.dart';
import 'care_log_entry.dart';
import 'log_type.dart';

/// Short labels for Today. Keep notes and other history details off the tiles.
class LastLogSummary {
  const LastLogSummary(this.when, this.detail);

  final String when;
  final String? detail;

  factory LastLogSummary.fromEntry(
    CareLogEntry entry,
    AppL10n l10n, {
    required DateTime now,
    required bool useImperial,
  }) {
    final details = entry.details;
    final time = entry.type == LogType.sleep
        ? AwakeWindow.sleepEndFor(entry) ?? entry.loggedAt
        : entry.loggedAt;
    final minutes = now.difference(time).inMinutes;
    final when = switch (minutes) {
      < 1 => l10n.todayLastLogJustNow,
      < Duration.minutesPerDay => l10n.todayLastLogAgo(
        ClockFormat.shortDuration(l10n, minutes),
      ),
      _ => DateFormat.yMMMd(l10n.localeName).format(time.toLocal()),
    };

    final detail = switch (entry.type) {
      LogType.feed => _feed(details, l10n, useImperial),
      LogType.diaper when details.wet == true && details.dirty == true =>
        l10n.todayDiaperMixed,
      LogType.diaper when details.wet == true => l10n.diaperLogsWet,
      LogType.diaper when details.dirty == true => l10n.todayDiaperDirty,
      LogType.sleep => switch (details.resolvedSleepDurationMinutes) {
        final duration? when duration > 0 => l10n.todaySleptFor(
          ClockFormat.shortDuration(l10n, duration),
        ),
        _ => null,
      },
      _ => null,
    };
    return LastLogSummary(when, detail);
  }

  static String? _feed(CareLogDetails details, AppL10n l10n, bool imperial) {
    final ml = details.bottleMl;
    if (ml != null) {
      return VolumeUnits.formatBottleMl(ml, useImperial: imperial);
    }

    final label = switch (details.feedMode) {
      'formula' => l10n.feedModeFormula,
      'bottle' => l10n.summaryBottle,
      'breast' when details.breastDelivery == 'pumped' =>
        l10n.feedDeliveryPumped,
      'breast' => switch (details.breastSide) {
        'left' => l10n.feedSideLeft,
        'right' => l10n.feedSideRight,
        'both' => l10n.feedSideBoth,
        _ => l10n.feedModeBreast,
      },
      _ => null,
    };
    final parts = [
      ?label,
      if (details.nursing case final session?)
        ClockFormat.timedDuration(l10n, session.total)
      else if (details.feedDurationMinutes case final minutes?)
        ClockFormat.shortDuration(l10n, minutes),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}
