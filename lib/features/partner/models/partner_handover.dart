import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../../today/models/care_log_entry.dart';
import '../../today/models/log_type.dart';
import '../../today/models/today_summary.dart';

/// Identifies exactly what was reviewed on this device. A timestamp alone
/// would lose late offline entries, backdated feeds and edits to older notes.
class HandoverReadState {
  const HandoverReadState({this.at, this.versions = const {}});

  final DateTime? at;
  final Map<String, String> versions;

  static String version(CareLogEntry entry) => const Uuid().v5(
    Namespace.url.value,
    jsonEncode([
      entry.id,
      entry.type.apiType,
      entry.loggedAt.millisecondsSinceEpoch,
      entry.details.toJsonString(),
      entry.note,
    ]),
  );

  String encode() =>
      jsonEncode({'at': at?.millisecondsSinceEpoch, 'versions': versions});

  static HandoverReadState decode(String? raw) {
    if (raw != null) {
      final data = jsonDecode(raw);
      if (data case {
        'at': int millis,
        'versions': Map<String, dynamic> versions,
      }) {
        return HandoverReadState(
          at: DateTime.fromMillisecondsSinceEpoch(millis),
          versions: Map<String, String>.from(versions),
        );
      }
    }
    return const HandoverReadState();
  }
}

class PartnerHandover {
  PartnerHandover._(this.all, this.unread, this.reviewed, this.previous);

  final List<CareLogEntry> all;
  final List<CareLogEntry> unread;
  final HandoverReadState reviewed;
  final HandoverReadState previous;

  static const window = Duration(hours: 24);

  factory PartnerHandover.build({
    required Iterable<CareLogEntry> entries,
    required Set<String> partnerIds,
    required DateTime now,
    required HandoverReadState previous,
  }) {
    final start = now.subtract(window);
    final versions = <String, String>{};
    final all = <CareLogEntry>[];
    final unread = <CareLogEntry>[];
    for (final entry in entries) {
      if (!partnerIds.contains(entry.loggedByUserId) ||
          entry.deletedAt != null ||
          entry.loggedAt.isAfter(now) ||
          versions.containsKey(entry.id)) {
        continue;
      }
      if (entry.loggedAt.isBefore(start) &&
          entry.details.sleepInProgress != true &&
          entry.details.nursing?.inProgress != true) {
        continue;
      }
      final version = HandoverReadState.version(entry);
      versions[entry.id] = version;
      all.add(entry);
      if (previous.versions[entry.id] != version) unread.add(entry);
    }
    int newestFirst(CareLogEntry a, CareLogEntry b) =>
        b.loggedAt.compareTo(a.loggedAt);
    return PartnerHandover._(
      all..sort(newestFirst),
      unread..sort(newestFirst),
      HandoverReadState(at: now, versions: versions),
      previous,
    );
  }
}

/// Aggregates only what was logged. Mixed diapers count once, and milk
/// volume is the recorded bottle total, excluding pumping and nursing.
class HandoverSummary {
  HandoverSummary(List<CareLogEntry> entries, DateTime now) {
    final start = now.subtract(PartnerHandover.window);
    final sleeps = <({DateTime start, DateTime end})>[];
    for (final entry in entries) {
      final details = entry.details;
      switch (entry.type) {
        case LogType.feed:
          if (details.nursing?.inProgress == true) {
            nursingPaused = details.nursing!.paused;
            continue;
          }
          feeds++;
          final ml = details.bottleMl ?? 0;
          if (ml > 0 &&
              details.nursing == null &&
              details.breastDelivery != 'direct') {
            bottleMl += ml;
          }
        case LogType.diaper:
          diapers++;
          if (details.wet == true && details.dirty == true) {
            mixed++;
          } else if (details.wet == true) {
            wet++;
          } else if (details.dirty == true) {
            dirty++;
          }
        case LogType.sleep:
          sleepsLogged++;
          sleeping |= details.sleepInProgress == true;
          final span = TodaySummary.sleepInterval(entry, now);
          if (span != null) sleeps.add(span);
        case LogType.medication:
          medications++;
        case LogType.pumping:
          pumping++;
        case LogType.solids:
          solids++;
        case LogType.tummyTime:
          tummyTime++;
      }
    }

    // Only the part inside the handover window counts. Overlapping logs
    // should never count the same minutes of sleep twice.
    sleeps.sort((a, b) => a.start.compareTo(b.start));
    var cursor = start;
    var duration = Duration.zero;
    for (final span in sleeps) {
      final from = span.start.isAfter(cursor) ? span.start : cursor;
      final until = span.end.isBefore(now) ? span.end : now;
      if (until.isAfter(from)) {
        duration += until.difference(from);
        cursor = until;
      }
    }
    sleepMinutes = duration.inMinutes;
  }

  int feeds = 0;
  int bottleMl = 0;
  int diapers = 0;
  int wet = 0;
  int dirty = 0;
  int mixed = 0;
  int sleepMinutes = 0;
  int sleepsLogged = 0;
  int medications = 0;
  int pumping = 0;
  int solids = 0;
  int tummyTime = 0;
  bool sleeping = false;
  bool? nursingPaused;
}
