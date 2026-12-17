import 'package:enfold/features/partner/models/partner_handover.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/care_log_entry.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 16, 6);
  DateTime ago(int minutes) => now.subtract(Duration(minutes: minutes));

  CareLogEntry log(
    String id, {
    String? author = 'partner',
    int minutes = 60,
    LogType type = LogType.feed,
    CareLogDetails details = CareLogDetails.empty,
    bool deleted = false,
    String note = '',
  }) => CareLogEntry(
    id: id,
    type: type,
    loggedAt: ago(minutes),
    pendingSync: false,
    loggedByUserId: author,
    deletedAt: deleted ? now : null,
    details: details,
    note: note,
  );

  PartnerHandover build(
    List<CareLogEntry> entries, {
    HandoverReadState? read,
  }) => PartnerHandover.build(
    entries: entries,
    now: now,
    partnerIds: {'partner', 'other'},
    previous: read ?? const HandoverReadState(),
  );

  test(
    'only current partners, including yesterday, with no duplicates or future logs',
    () {
      final view = build([
        log('mine', author: 'me'),
        log('anonymous', author: null),
        log('former', author: 'former'),
        log('yesterday', minutes: 720),
        log('expired', minutes: 1441),
        log('deleted', deleted: true),
        log('future', minutes: -1),
        log('morning', author: 'other'),
        log('morning', author: 'other'),
      ]);
      expect(view.all.map((e) => e.id), ['morning', 'yesterday']);
      expect(view.unread, view.all);
    },
  );

  test(
    'read state survives a restart and does not lose edits or late arrivals',
    () {
      final first = build([log('feed', note: 'First note'), log('same')]);
      final saved = first.reviewed.encode();
      expect(saved, isNot(contains('First note')));
      final read = HandoverReadState.decode(saved);
      expect(build(first.all, read: read).unread, isEmpty);
      final second = build([
        log('feed', note: 'Corrected note'),
        log('same'),
        log('late', minutes: 725),
      ], read: read);
      expect(second.unread.map((e) => e.id), ['feed', 'late']);
      expect(second.all, hasLength(3));
      expect(build(second.all, read: second.reviewed).unread, isEmpty);
    },
  );

  test(
    'sleep counts only the overlap with 24 hours, merging overlaps and live sleep',
    () {
      final view = build([
        log(
          'first',
          type: LogType.sleep,
          minutes: 1400,
          details: const CareLogDetails(durationMinutes: 90),
        ),
        log(
          'second',
          type: LogType.sleep,
          minutes: 1380,
          details: const CareLogDetails(durationMinutes: 40),
        ),
        log(
          'open',
          type: LogType.sleep,
          minutes: 125,
          details: CareLogDetails(sleepStart: ago(125), sleepInProgress: true),
        ),
      ]);
      final totals = HandoverSummary(view.unread, now);
      expect(totals.sleepMinutes, 185);
      expect(totals.sleeping, isTrue);
      final overnight = log(
        'long',
        type: LogType.sleep,
        minutes: 1470,
        details: CareLogDetails(sleepStart: ago(1470), sleepInProgress: true),
      );
      expect(HandoverSummary(build([overnight]).all, now).sleepMinutes, 1440);
    },
  );

  test('milk, nursing, mixed diapers and other activities stay distinct', () {
    final nursing = NursingSession.start(NursingSide.left, ago(20));
    final entries = [
      log('a', details: const CareLogDetails(bottleMl: 60)),
      log('b', details: const CareLogDetails(bottleMl: 120)),
      log(
        'c',
        type: LogType.pumping,
        details: const CareLogDetails(bottleMl: 70),
      ),
      log('live', details: CareLogDetails.fromNursing(nursing)),
      log(
        'wet',
        type: LogType.diaper,
        details: const CareLogDetails(wet: true),
      ),
      log(
        'dirty',
        type: LogType.diaper,
        details: const CareLogDetails(dirty: true),
      ),
      log(
        'both',
        type: LogType.diaper,
        details: const CareLogDetails(wet: true, dirty: true),
      ),
      log('unspecified', type: LogType.diaper),
      log('vitamin', type: LogType.medication),
      log('tummy', type: LogType.tummyTime),
    ];
    final view = build(entries);
    final totals = HandoverSummary(view.all, now);
    expect(totals.feeds, 2);
    expect(totals.bottleMl, 180);
    expect(totals.nursingPaused, isFalse);
    expect(totals.diapers, 4);
    expect([totals.wet, totals.dirty, totals.mixed], [1, 1, 1]);
    expect(totals.medications, 1);
    expect(totals.pumping, 1);
    expect(totals.tummyTime, 1);
    final finished = nursing.apply(NursingAction.finish, now);
    final next = build([
      log('live', details: CareLogDetails.fromNursing(finished)),
    ], read: view.reviewed);
    expect(HandoverSummary(next.unread, now).feeds, 1);
  });
}
