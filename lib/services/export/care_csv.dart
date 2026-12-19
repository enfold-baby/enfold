import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:csv/csv.dart';
import 'package:uuid/uuid.dart';

import '../../features/solids/solid_meal.dart';
import '../../features/today/models/care_log_details.dart';
import '../../features/today/models/care_log_entry.dart';
import '../../features/today/models/log_type.dart';
import '../../features/today/models/nursing_session.dart';
import '../../l10n/generated/app_localizations.dart';

enum CsvIssue { date, type, value, columns, duplicate, repeated }

class CsvRow {
  const CsvRow(this.number, this.entry, [this.issue]);
  final int number;
  final CareLogEntry? entry;
  final CsvIssue? issue;

  CsvRow skipped(CsvIssue reason) => CsvRow(number, entry, reason);
}

enum CsvFailure { tooLarge, format, changed, empty }

/// A flat table, with dates independent of clock settings and amounts always in
/// millilitres. Code names are also accepted for hand-written input files.
abstract final class CareCsv {
  static const maxBytes = 8 * 1024 * 1024;
  static const maxRows = 20000;
  static const fields = [
    'type',
    'occurred_at',
    'note',
    'bottle_ml',
    'duration_minutes',
    'sleep_start',
    'sleep_end',
    'feed_mode',
    'breast_delivery',
    'breast_side',
    'left_ms',
    'right_ms',
    'last_side',
    'wet',
    'dirty',
    'stool_consistency',
    'medication_category',
    'medication_name',
    'medication_dose',
    'food',
    'allergens',
    'observation',
    'entry_key',
  ];

  static final _locales = [
    for (final tag in ['en', 'ro']) lookupAppL10n(Locale(tag)),
  ];
  static final _headers = {
    for (final name in fields) name: name,
    for (final locale in _locales)
      for (final (i, title) in locale.csvHeaders.split('|').indexed)
        title.toLowerCase(): fields[i],
  };
  static final _types = {
    for (final t in LogType.values) t.formSegment: t,
    for (final locale in _locales)
      for (final t in LogType.values) t.label(locale).toLowerCase(): t,
    'feeding': LogType.feed,
    'pumping': LogType.pumping,
    'tummy_time': LogType.tummyTime,
    'tummy time': LogType.tummyTime,
    'timp pe burtică': LogType.tummyTime,
  };

  // Keep the content comparison language-independent. Both localized choices
  // and their stable codes are understood regardless of the phone's language.
  static Map<String, String> _labels(AppL10n l) => {
    'breast': l.feedModeBreast,
    'formula': l.feedModeFormula,
    'bottle': l.quickBottleButton,
    'direct': l.feedDeliveryDirect,
    'pumped': l.feedDeliveryPumped,
    'left': l.feedSideLeft,
    'right': l.feedSideRight,
    'both': l.feedSideBoth,
    'normal': l.summaryStoolNormal,
    'soft': l.summaryStoolSoft,
    'hard': l.summaryStoolHard,
    'loose': l.summaryStoolLoose,
    'vitamin': l.medicationCategoryVitamin,
    'supplement': l.medicationCategorySupplement,
    'medication': l.medicationCategoryMedication,
    for (final tag in FoodAllergen.values) tag.name: tag.label(l),
    for (final value in MealObservation.values) value.name: value.label(l),
  };
  static final _codes = {
    for (final l in _locales)
      for (final pair in _labels(l).entries) pair.value.toLowerCase(): pair.key,
  };

  // A file cannot name an existing database ID or carry an account identifier.
  static String keyFor(String id) =>
      const Uuid().v5(Namespace.url.value, 'enfold:entry:$id');

  static String _stamp(DateTime? t) => t?.toUtc().toIso8601String() ?? '';
  static String _flag(bool? b) => b == null
      ? ''
      : b
      ? '1'
      : '0';

  // Quotes alone don't stop a spreadsheet from evaluating a formula. Also
  // escape a leading apostrophe so a round trip preserves the original text.
  static final _unsafe = RegExp(r"^(?:'|[\t\r\n]|[\s\uFEFF]*[=+@\-＝＋＠－])");
  static String _protect(String? value) {
    final s = value ?? '';
    return _unsafe.hasMatch(s) ? "'$s" : s;
  }

  static List<String> _values(
    CareLogEntry entry, [
    Map<String, String>? labels,
  ]) {
    String label(String? code) => _protect(labels?[code] ?? code);
    final d = entry.details;
    final n = d.nursing;
    return [
      _stamp(entry.loggedAt),
      _protect(entry.note),
      d.bottleMl?.toString() ?? '',
      (d.feedDurationMinutes ?? d.durationMinutes)?.toString() ?? '',
      _stamp(d.sleepStart),
      _stamp(d.sleepEnd),
      label(d.feedMode),
      label(d.breastDelivery),
      label(d.breastSide),
      n?.left.inMilliseconds.toString() ?? '',
      n?.right.inMilliseconds.toString() ?? '',
      label(n?.side.name),
      _flag(d.wet),
      _flag(d.dirty),
      label(d.stoolConsistency),
      label(d.medicationCategory),
      _protect(d.medicationName),
      _protect(d.medicationDose),
      _protect(d.meal?.food),
      d.meal?.orderedTags.map((tag) => label(tag.name)).join('|') ?? '',
      label(d.meal?.observation.name),
    ];
  }

  static String fingerprint(CareLogEntry e) =>
      jsonEncode([e.type.name, ..._values(e)]);

  static Uint8List encode(List<CareLogEntry> entries, String language) {
    if (entries.length > maxRows) throw CsvFailure.tooLarge;
    final locale = lookupAppL10n(Locale(language));
    final labels = _labels(locale);
    final table = [
      locale.csvHeaders.split('|'),
      for (final e in entries)
        if (e.deletedAt == null &&
            e.details.sleepInProgress != true &&
            e.details.nursing?.inProgress != true)
          [e.type.label(locale), ..._values(e, labels), keyFor(e.id)],
    ];
    final csv = const ListToCsvConverter(eol: '\n').convert(table);
    final bytes = utf8.encode('\uFEFF$csv');
    if (bytes.length > maxBytes) throw CsvFailure.tooLarge;
    return bytes;
  }

  static List<CsvRow> decode(Uint8List bytes) {
    if (bytes.length > maxBytes) throw CsvFailure.tooLarge;
    try {
      final text = utf8
          .decode(bytes)
          .replaceAll('\r\n', '\n')
          .replaceAll('\r', '\n');
      if (text.isEmpty || text.contains('\u0000')) throw CsvFailure.format;
      final first = text.substring(
        0,
        !text.contains('\n') ? text.length : text.indexOf('\n'),
      );
      // Reject pathological inputs before expanding them into millions of cells.
      if (first.length > 4096 ||
          RegExp('[,;\n]').allMatches(text).length > maxRows * 40) {
        throw CsvFailure.tooLarge;
      }
      final delimiter = first.contains(';') ? ';' : ',';
      final rows = CsvToListConverter(
        fieldDelimiter: delimiter,
        eol: '\n',
        allowInvalid: false,
        shouldParseNumbers: false,
        convertEmptyTo: '',
      ).convert(text);
      if (rows.isEmpty) throw CsvFailure.format;
      if (rows.length > maxRows + 1) throw CsvFailure.tooLarge;
      final keys = [
        for (final cell in rows.first)
          _headers[cell.toString().trim().toLowerCase()] ??
              (throw CsvFailure.format),
      ];
      if (!keys.contains('type') ||
          !keys.contains('occurred_at') ||
          keys.toSet().length != keys.length) {
        throw CsvFailure.format;
      }
      final result = <CsvRow>[];
      for (var i = 1; i < rows.length; i++) {
        final cells = rows[i].cast<String>();
        if (cells.every((s) => s.trim().isEmpty)) continue;
        try {
          if (cells.length != keys.length) throw CsvIssue.columns;
          result.add(CsvRow(i + 1, _parse(Map.fromIterables(keys, cells))));
        } on CsvIssue catch (reason) {
          result.add(CsvRow(i + 1, null, reason));
        }
      }
      return result;
    } on CsvFailure {
      rethrow;
    } catch (_) {
      throw CsvFailure.format;
    }
  }

  // DateTime.parse silently rolls 31 February into March. Validate the civil
  // fields before applying an optional UTC offset.
  static final _timestamp = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[T ](\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,6})?)?(Z|[+-]\d\d:\d\d)?$',
  );
  static DateTime _date(String text) {
    final m = _timestamp.firstMatch(text);
    if (m == null) throw CsvIssue.date;
    int part(int i) => int.parse(m[i] ?? '0');
    final zone = m[7];
    if (zone != null &&
        zone != 'Z' &&
        (int.parse(zone.substring(1, 3)) > 14 ||
            int.parse(zone.substring(4)) > 59)) {
      throw CsvIssue.date;
    }
    final t = DateTime.tryParse(text)?.toLocal();
    final civil = DateTime.utc(part(1), part(2), part(3));
    if (t == null ||
        part(1) < 1900 ||
        part(1) > 9998 ||
        civil.month != part(2) ||
        civil.day != part(3) ||
        part(4) > 23 ||
        part(5) > 59 ||
        part(6) > 59 ||
        (zone == null && (t.hour != part(4) || t.day != part(3)))) {
      throw CsvIssue.date;
    }
    return t;
  }

  static CareLogEntry _parse(Map<String, String> cells) {
    String? value(String name) {
      final s = cells.remove(name)?.trim();
      return s == null || s.isEmpty ? null : s;
    }

    String? freeText(String name) {
      final s = cells.remove(name);
      if (s == null || s.isEmpty) return null;
      if (s.length > 16000) throw CsvIssue.value;
      return s.startsWith("'") && _unsafe.hasMatch(s.substring(1))
          ? s.substring(1)
          : s;
    }

    String? code(String field, List<String> allowed) {
      final raw = value(field)?.toLowerCase();
      final s = _codes[raw] ?? raw;
      if (s != null && !allowed.contains(s)) throw CsvIssue.value;
      return s;
    }

    int? number(String field, {int limit = 100000}) {
      final s = value(field);
      if (s == null) return null;
      final n = int.tryParse(s, radix: 10);
      if (n == null || n < 0 || n > limit) throw CsvIssue.value;
      return n;
    }

    bool? flag(String name) => switch (value(name)?.toLowerCase()) {
      null => null,
      '1' || 'true' || 'yes' || 'da' => true,
      '0' || 'false' || 'no' || 'nu' => false,
      _ => throw CsvIssue.value,
    };
    final type = _types[value('type')?.toLowerCase()] ?? (throw CsvIssue.type);
    final time = _date(value('occurred_at') ?? '');
    final note = freeText('note') ?? '';
    final key = value('entry_key') ?? '';
    if (key.isNotEmpty && !Uuid.isValidUUID(fromString: key)) {
      throw CsvIssue.value;
    }
    const sides = ['left', 'right', 'both'];
    final int? minutes =
        type == LogType.diaper ||
            type == LogType.medication ||
            type == LogType.solids
        ? null
        : number('duration_minutes');
    late final CareLogDetails details;
    switch (type) {
      case LogType.feed:
        final mode = code('feed_mode', ['breast', 'formula', 'bottle']);
        final delivery = code('breast_delivery', ['direct', 'pumped']);
        final side = code('breast_side', sides);
        final ml = number('bottle_ml');
        final left = number('left_ms', limit: 604800000);
        final right = number('right_ms', limit: 604800000);
        final last = code('last_side', ['left', 'right']);
        NursingSession? nursing;
        if (left != null || right != null || last != null) {
          if (left == null ||
              right == null ||
              last == null ||
              mode != 'breast' ||
              delivery != 'direct' ||
              ml != null ||
              minutes != (left + right) ~/ 60000) {
            throw CsvIssue.value;
          }
          nursing = NursingSession.fromJson({
            'in_progress': false,
            'left_ms': left,
            'right_ms': right,
            'side': last,
          });
          if (nursing == null || nursing.breastSide != side) {
            throw CsvIssue.value;
          }
        }
        details = CareLogDetails(
          feedMode: mode ?? (ml == null ? null : 'bottle'),
          breastDelivery: delivery,
          breastSide: side,
          bottleMl: ml,
          feedDurationMinutes: minutes,
          nursing: nursing,
        );
      case LogType.sleep:
        final start = value('sleep_start'), end = value('sleep_end');
        final from = start == null ? null : _date(start);
        final until = end == null ? time : _date(end);
        if (until.millisecondsSinceEpoch ~/ 1000 !=
                time.millisecondsSinceEpoch ~/ 1000 ||
            (from != null &&
                (until.isBefore(from) ||
                    (minutes != null &&
                        until.difference(from).inMinutes != minutes)))) {
          throw CsvIssue.date;
        }
        if (from == null && minutes == null) throw CsvIssue.value;
        details = CareLogDetails(
          sleepStart: from,
          sleepEnd: from == null && end == null ? null : until,
          durationMinutes: minutes ?? until.difference(from!).inMinutes,
          sleepInProgress: false,
        );
      case LogType.diaper:
        details = CareLogDetails(
          wet: flag('wet'),
          dirty: flag('dirty'),
          stoolConsistency: code('stool_consistency', [
            'normal',
            'soft',
            'hard',
            'loose',
          ]),
        );
      case LogType.medication:
        final name = freeText('medication_name');
        if (name == null || name.trim().isEmpty) throw CsvIssue.value;
        details = CareLogDetails(
          medicationCategory: code('medication_category', [
            'vitamin',
            'supplement',
            'medication',
          ]),
          medicationName: name,
          medicationDose: freeText('medication_dose'),
        );
      case LogType.pumping:
        details = CareLogDetails(
          breastSide: code('breast_side', sides),
          bottleMl: number('bottle_ml'),
          durationMinutes: minutes,
        );
      case LogType.solids:
        final food = freeText('food')?.trim() ?? '';
        if (food.isEmpty || food.runes.length > SolidMeal.maxFoodLength) {
          throw CsvIssue.value;
        }
        final allergens = <FoodAllergen>{};
        for (final raw in value('allergens')?.split('|') ?? const <String>[]) {
          final text = raw.trim().toLowerCase();
          final tag = FoodAllergen.values
              .where((tag) => tag.name == (_codes[text] ?? text))
              .firstOrNull;
          if (tag == null || !allergens.add(tag)) throw CsvIssue.value;
        }
        final text = value('observation')?.toLowerCase();
        final observation = text == null
            ? MealObservation.unrecorded
            : MealObservation.values
                  .where(
                    (o) =>
                        o.name.toLowerCase() ==
                        (_codes[text] ?? text).toLowerCase(),
                  )
                  .firstOrNull;
        if (observation == null) throw CsvIssue.value;
        details = CareLogDetails(
          meal: SolidMeal(
            food: food,
            allergens: allergens,
            observation: observation,
          ),
        );
      case LogType.tummyTime:
        if (minutes == null || minutes == 0) throw CsvIssue.value;
        details = CareLogDetails(
          activity: CareLogDetails.tummyTimeActivity,
          durationMinutes: minutes,
        );
    }
    if (cells.values.any((s) => s.trim().isNotEmpty)) throw CsvIssue.value;
    return CareLogEntry(
      id: key,
      type: type,
      loggedAt: DateTime.fromMillisecondsSinceEpoch(
        time.millisecondsSinceEpoch ~/ 1000 * 1000,
      ),
      pendingSync: true,
      note: note,
      details: details,
    );
  }
}
