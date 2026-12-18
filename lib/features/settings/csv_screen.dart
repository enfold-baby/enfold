import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../baby/widgets/baby_switcher.dart';
import '../../core/datetime/calendar_day.dart';
import '../../core/datetime/clock_format.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/auth/auth_providers.dart';
import '../../services/database/care_log_dao.dart';
import '../../services/database/database_provider.dart';
import '../../services/export/care_csv.dart';
import '../../services/export/csv_files.dart';
import '../../services/export/csv_store.dart';
import '../../services/sync/sync_providers.dart';
import '../../widgets/bloom_surface.dart';
import '../today/providers/today_log_provider.dart';
import 'providers/time_format_providers.dart';
import 'providers/units_providers.dart';

AppBar _header(BuildContext context, String title) => AppBar(
  toolbarHeight: MediaQuery.textScalerOf(context).scale(20) > 22
      ? 78
      : kToolbarHeight,
  titleSpacing: 8,
  title: Text(
    title,
    maxLines: 2,
    softWrap: true,
    style: const TextStyle(fontSize: 20),
  ),
);

enum _Period { all, week, month, custom }

class CsvScreen extends ConsumerStatefulWidget {
  const CsvScreen({super.key});

  @override
  ConsumerState<CsvScreen> createState() => _CsvScreenState();
}

class _CsvScreenState extends ConsumerState<CsvScreen> {
  _Period _period = _Period.all;
  DateTimeRange? _custom;
  bool _busy = false;

  Future<void> _select(_Period period) async {
    if (period == _Period.custom) {
      final range = await showDateRangePicker(
        context: context,
        firstDate: DateTime(1900),
        lastDate: DateTime.now(),
        initialDateRange: _custom,
      );
      if (!mounted || range == null) return;
      _custom = range;
    }
    setState(() => _period = period);
  }

  Future<CsvStore> _store() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final db = container.read(databaseProvider);
    final user = (await container.read(authSessionProvider.future))?.user;
    final id = await db.careLogDao.ensureDefaultBaby();
    final baby = await db.careLogDao.getBaby(id);
    if (baby == null) throw CsvFailure.changed;
    return CsvStore(
      db,
      baby,
      user,
      () => container.read(authSessionProvider).valueOrNull?.user.id,
    );
  }

  Future<void> _run(
    Future<String?> Function(AppL10n, CsvFiles) transfer,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    final l10n = AppL10n.of(context);
    String? message;
    try {
      message = await transfer(l10n, ref.read(csvFilesProvider));
    } catch (e) {
      message = switch (e) {
        CsvFailure.empty => l10n.csvEmpty,
        CsvFailure.format => l10n.csvBadFile,
        CsvFailure.tooLarge => l10n.csvTooLarge,
        CsvFailure.changed => l10n.csvChanged,
        _ => l10n.csvFailed,
      };
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && message != null) {
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<String?> _export(AppL10n l10n, CsvFiles files) async {
    final store = await _store();
    final today = calendarDayStart(DateTime.now());
    final start = switch (_period) {
      _Period.all => null,
      _Period.week => DateTime(today.year, today.month, today.day - 6),
      _Period.month => DateTime(today.year, today.month, today.day - 29),
      _Period.custom => _custom!.start,
    };
    final last = _period == _Period.custom ? _custom!.end : today;
    final bytes = await store.export(
      l10n.localeName,
      start: start,
      end: start == null ? null : DateTime(last.year, last.month, last.day + 1),
    );
    if (!mounted) return null;
    final name = 'enfold-${DateFormat('yyyy-MM-dd').format(today)}.csv';
    return await files.save(name, bytes) ? l10n.csvSaved : null;
  }

  Future<String?> _template(AppL10n l10n, CsvFiles files) async {
    final bytes = CareCsv.encode([], l10n.localeName);
    return await files.save('enfold-${l10n.localeName}.csv', bytes)
        ? l10n.csvSaved
        : null;
  }

  Future<String?> _import(AppL10n l10n, CsvFiles files) async {
    final store = await _store();
    if (!mounted) return null;
    final bytes = await files.open();
    if (!mounted || bytes == null) return null;
    final preview = await store.preview(bytes);
    if (!mounted) return null;
    if (preview.rows.isEmpty) return l10n.csvNoNew;
    final count = await Navigator.of(
      context,
    ).push<int>(MaterialPageRoute(builder: (_) => _Review(store, preview)));
    return count == null ? null : l10n.csvAdded(count);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final date = DateFormat.yMMMd(l.localeName);
    final accent = AppColors.accent(theme.brightness);
    Widget heading(IconData icon, String title) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Icon(icon, color: accent),
          const SizedBox(width: 10),
          Expanded(child: Text(title, style: theme.textTheme.titleLarge)),
        ],
      ),
    );
    return Scaffold(
      appBar: _header(context, l.csvTitle),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const BabyContext(profileOnly: true),
            BloomSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heading(Icons.file_download_outlined, l.csvExport),
                  Text(l.csvExportBody),
                  const SizedBox(height: 16),
                  Text(l.csvPeriod, style: theme.textTheme.titleSmall),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final (period, name) in [
                        (_Period.all, l.csvAll),
                        (_Period.week, l.logsPeriodLast7Days),
                        (_Period.month, l.logsPeriodLast30Days),
                        (_Period.custom, l.csvCustom),
                      ])
                        ChoiceChip(
                          key: Key('csv_${period.name}'),
                          label: Text(name),
                          avatar: period == _Period.custom
                              ? const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 16,
                                )
                              : null,
                          selected: _period == period,
                          onSelected: _busy ? null : (_) => _select(period),
                        ),
                    ],
                  ),
                  if (_period == _Period.custom)
                    Text(
                      '${date.format(_custom!.start)} – ${date.format(_custom!.end)}',
                    ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.lock_outline, size: 18, color: accent),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l.csvPrivacy,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  FilledButton(
                    key: const Key('csv_export'),
                    onPressed: _busy ? null : () => _run(_export),
                    child: Text(l.csvExport),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            BloomSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  heading(Icons.file_upload_outlined, l.csvImport),
                  Text(l.csvImportBody),
                  const SizedBox(height: 14),
                  FilledButton(
                    key: const Key('csv_open'),
                    onPressed: _busy ? null : () => _run(_import),
                    child: Text(l.csvPick, textAlign: TextAlign.center),
                  ),
                  TextButton(
                    key: const Key('csv_template'),
                    onPressed: _busy ? null : () => _run(_template),
                    child: Text(l.csvTemplate, textAlign: TextAlign.center),
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(l.csvHelp),
                    children: [
                      Text(l.csvFormat),
                      const SizedBox(height: 12),
                      Text(l.csvTypes),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _busy ? const LinearProgressIndicator() : null,
    );
  }
}

enum _Group { ready, duplicates, invalid }

class _Review extends ConsumerStatefulWidget {
  const _Review(this.store, this.preview);
  final CsvStore store;
  final CsvPreview preview;

  @override
  ConsumerState<_Review> createState() => _ReviewState();
}

class _ReviewState extends ConsumerState<_Review> {
  late _Group _group = widget.preview.ready.isNotEmpty
      ? _Group.ready
      : widget.preview.invalid.isNotEmpty
      ? _Group.invalid
      : _Group.duplicates;
  bool _saving = false;
  bool _changed = false;

  Future<void> _apply() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final count = await widget.store.apply(widget.preview);
      if (!mounted) return;
      if (count > 0) {
        ref.invalidate(bottleHistoryProvider);
        unawaited(ref.read(syncActionsProvider).syncIfSignedIn());
      }
      Navigator.pop(context, count);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _changed = e == CsvFailure.changed;
      });
      if (!_changed) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(AppL10n.of(context).csvFailed)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final p = widget.preview;
    final userId = ref.watch(authSessionProvider).valueOrNull?.user.id;
    final changed = _changed || widget.store.userId != userId;
    final name = widget.store.babyName;
    final rows = switch (_group) {
      _Group.ready => p.ready,
      _Group.duplicates => p.duplicates,
      _Group.invalid => p.invalid,
    };
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: _header(context, l.csvPreview),
        body: SafeArea(
          child: changed
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(l.csvChanged),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  itemCount: rows.length + 1,
                  itemBuilder: (_, i) {
                    if (i > 0) return _RowCard(rows[i - 1]);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name == CareLogDao.defaultBabyName
                              ? l.commonBabyFallbackName
                              : name,
                          style: theme.textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(l.csvPreviewBody),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (final (group, title, count) in [
                              (_Group.ready, l.csvReady, p.ready.length),
                              (
                                _Group.duplicates,
                                l.csvDuplicates,
                                p.duplicates.length,
                              ),
                              (_Group.invalid, l.csvInvalid, p.invalid.length),
                            ])
                              ChoiceChip(
                                key: Key('csv_${group.name}'),
                                label: Text('$title · $count'),
                                selected: _group == group,
                                onSelected: count == 0 || _saving
                                    ? null
                                    : (_) => setState(() => _group = group),
                              ),
                          ],
                        ),
                        if (p.ready.isEmpty) Text(l.csvNoNew),
                        const SizedBox(height: 10),
                      ],
                    );
                  },
                ),
        ),
        bottomNavigationBar: changed
            ? null
            : SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: _saving
                    ? const LinearProgressIndicator()
                    : OverflowBar(
                        alignment: MainAxisAlignment.spaceBetween,
                        overflowAlignment: OverflowBarAlignment.center,
                        children: [
                          TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(l.commonCancel),
                          ),
                          if (p.ready.isNotEmpty)
                            FilledButton(
                              key: const Key('csv_apply'),
                              onPressed: _apply,
                              child: Text(
                                l.csvApply(p.ready.length),
                                textAlign: TextAlign.center,
                              ),
                            ),
                        ],
                      ),
              ),
      ),
    );
  }
}

class _RowCard extends ConsumerWidget {
  const _RowCard(this.row);
  final CsvRow row;

  String _dateAndTime(DateTime time, AppL10n l, bool use24Hour) {
    final date = DateFormat.yMMMd(l.localeName).format(time);
    final clock = ClockFormat.formatTime(
      time,
      locale: l.localeName,
      use24Hour: use24Hour,
    );
    return '$date · $clock';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final entry = row.entry;
    final error = AppColors.readableInk(AppColors.bloomDeep, theme.brightness);
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final imperial = ref.watch(useImperialUnitsProvider).valueOrNull ?? false;
    final issue = switch (row.issue) {
      CsvIssue.columns => l.csvInvalidRow,
      CsvIssue.date => l.csvInvalidDate,
      CsvIssue.type => l.csvInvalidType,
      CsvIssue.value => l.csvInvalidValue,
      CsvIssue.duplicate => l.csvDuplicate,
      CsvIssue.repeated => l.csvRepeated,
      null => null,
    };
    return BloomSurface(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                entry?.type.icon ?? Icons.error_outline,
                color: entry == null
                    ? error
                    : AppColors.accent(theme.brightness),
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  [
                    l.csvLine(row.number),
                    if (entry != null) entry.type.label(l),
                  ].join(' · '),
                  style: theme.textTheme.titleSmall,
                ),
              ),
            ],
          ),
          if (entry != null) ...[
            const SizedBox(height: 4),
            Text(
              [
                if (entry.details.sleepStart case final start?)
                  _dateAndTime(start, l, use24Hour),
                _dateAndTime(entry.loggedAt, l, use24Hour),
              ].join(' – '),
            ),
            if (entry.detailSummary(l, useImperial: imperial)
                case final detail?)
              Text(detail),
          ],
          if (issue != null) ...[
            const SizedBox(height: 4),
            Text(
              issue,
              style: TextStyle(
                color: entry == null
                    ? error
                    : AppColors.mutedText(theme.brightness),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
