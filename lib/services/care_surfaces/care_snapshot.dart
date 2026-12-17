import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../core/datetime/clock_format.dart';
import '../../features/today/models/care_log_entry.dart';
import '../../features/today/models/nursing_session.dart';
import '../../l10n/generated/app_localizations.dart';

/// The native surfaces only need presentation data. Never forward a care row,
/// account identifier, name or note to an extension or a notification.
class CareSnapshot {
  const CareSnapshot(this.l10n, {this.sleep, this.nursing, this.userId});

  final AppL10n l10n;
  final CareLogEntry? sleep;
  final CareLogEntry? nursing;
  final String? userId;

  // A control rendered before a side change, pause or edit must never act on
  // a later state. The opaque revision also keeps raw log IDs out of URLs.
  static String revision(CareLogEntry entry) => const Uuid().v5(
    Namespace.url.value,
    jsonEncode([
      entry.id,
      entry.loggedAt.millisecondsSinceEpoch,
      entry.details.toJsonString(),
    ]),
  );

  bool get canChangeNursing =>
      nursing != null &&
      (nursing!.loggedByUserId == null || nursing!.loggedByUserId == userId);

  Map<String, String> _action(CareLogEntry entry, String name, String title) =>
      {'command': '$name/${revision(entry)}', 'title': title};

  Map<String, Object> _sleep(CareLogEntry entry) => {
    'kind': 'sleep',
    'title': l10n.activeSleepTitle,
    'short': l10n.logTypeSleep,
    'base': (entry.details.sleepStart ?? entry.loggedAt).millisecondsSinceEpoch,
    'actions': [_action(entry, 'wake', l10n.activeSleepWakeUp)],
  };

  Map<String, Object> _nursing(CareLogEntry entry, NursingSession session) {
    final side = session.side == NursingSide.left
        ? l10n.feedSideLeft
        : l10n.feedSideRight;
    return {
      'kind': 'nurse',
      'title': '${l10n.nursingTitle} · $side',
      'short': side,
      // Subtract completed segments from the running segment's start.
      // No wall-clock time spent paused contributes to this stopwatch.
      if (session.runningSince case final since?)
        'base': since.subtract(session.total).millisecondsSinceEpoch
      else
        'paused': '${l10n.nursingPaused} · ${ClockFormat.timer(session.total)}',
      'actions': [
        if (canChangeNursing) ...[
          if (session.paused)
            _action(entry, 'resume', l10n.nursingResume)
          else
            _action(entry, 'pause', l10n.nursingPause),
          _action(entry, 'switch', l10n.careSwitchShortcut),
          _action(entry, 'finish', l10n.nursingFinish),
        ],
      ],
    };
  }

  String encode() => jsonEncode({
    'quick': l10n.todayQuickActionsTitle,
    'feed': l10n.logTypeFeed,
    'diaper': l10n.logTypeDiaper,
    'sleep': l10n.logTypeSleep,
    'nurse': l10n.careNurseShortcut,
    'channel': l10n.careTimersTitle,
    'open': l10n.careTimersOpen,
    'timers': [
      if (nursing?.details.nursing case final session? when session.inProgress)
        _nursing(nursing!, session),
      if (sleep?.details.sleepInProgress == true) _sleep(sleep!),
    ],
  });
}
