import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/database/app_database.dart';
import '../../../services/database/care_log_dao.dart';
import '../../../services/database/database_provider.dart';
import '../../../widgets/bloom_brand_mark.dart';
import '../../today/models/care_log_details.dart';
import '../providers/baby_profile_providers.dart';

final _timersProvider = StreamProvider.autoDispose<List<CareEvent>>(
  (ref) => ref.watch(databaseProvider).careLogDao.watchRunningTimers(),
);

String _label(Baby baby, List<Baby> babies, AppL10n l) {
  final name =
      baby.name.trim().isEmpty || baby.name == CareLogDao.defaultBabyName
      ? l.commonBabyFallbackName
      : baby.name;
  final matches = babies.where((b) => b.name == baby.name).toList();
  if (matches.length < 2) return name;
  return '$name · ${matches.indexWhere((b) => b.id == baby.id) + 1}';
}

/// A compact picker on Today and on the history and growth screens.
class BabySwitcher extends ConsumerWidget {
  const BabySwitcher({super.key, this.today = false});
  final bool today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final baby = ref.watch(activeBabyProvider).valueOrNull;
    final babies = ref.watch(babiesProvider).valueOrNull ?? const <Baby>[];
    if (!today && (baby == null || babies.length < 2)) {
      return const SizedBox.shrink();
    }
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final brand =
        baby == null ||
        (babies.length < 2 && baby.name == CareLogDao.defaultBabyName);
    final name = brand ? 'Enfold' : _label(baby, babies, l);
    return Padding(
      padding: EdgeInsets.only(right: today ? 0 : 12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * (today ? .65 : .43),
        ),
        child: Tooltip(
          message: l.babySwitch,
          child: InkWell(
            key: Key(today ? 'today_baby_switch' : 'baby_switch'),
            borderRadius: BorderRadius.circular(20),
            onTap: baby == null ? null : () => showBabyPicker(context),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: EdgeInsets.symmetric(horizontal: today ? 0 : 10),
              decoration: today
                  ? null
                  : BoxDecoration(
                      color: AppColors.softSurface(theme.brightness),
                      borderRadius: BorderRadius.circular(20),
                    ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (today) ...[
                    const BloomBrandMark(size: 30, showBackdrop: false),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: today
                          ? theme.textTheme.titleLarge
                          : theme.textTheme.titleSmall,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.keyboard_arrow_down_rounded,
                    color: AppColors.accent(theme.brightness),
                    size: 22,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Keep forms and exports labelled without allowing a switch mid-edit.
class BabyContext extends ConsumerWidget {
  const BabyContext({super.key, this.title, this.profileOnly = false});
  final Widget? title;
  final bool profileOnly;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final babies = ref.watch(babiesProvider).valueOrNull ?? const <Baby>[];
    final baby = ref.watch(activeBabyProvider).valueOrNull;
    if (babies.length < 2 || baby == null) {
      return title ?? const SizedBox.shrink();
    }
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final name = _label(baby, babies, l);
    if (title == null) {
      return Text(
        profileOnly ? '${l.settingsBabyTitle} · $name' : l.babyLoggingFor(name),
        style: theme.textTheme.titleSmall,
        textAlign: TextAlign.center,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Flexible(child: title!),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelLarge?.copyWith(
            color: AppColors.mutedText(theme.brightness),
          ),
        ),
      ],
    );
  }
}

Future<bool?> showBabyPicker(BuildContext context) =>
    showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: BabyList(inSheet: true),
        ),
      ),
    );

class BabyList extends ConsumerStatefulWidget {
  const BabyList({super.key, this.inSheet = false});
  final bool inSheet;
  @override
  ConsumerState<BabyList> createState() => _BabyListState();
}

class _BabyListState extends ConsumerState<BabyList> {
  bool _busy = false;
  Future<void> _select(String id) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await ref.read(babyProfileActionsProvider).select(id);
      if (mounted && widget.inSheet) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppL10n.of(context).babySwitchError)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add(Baby active) async {
    final added = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AddBaby(active),
    );
    if (mounted && added == true && widget.inSheet) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final babies = ref.watch(babiesProvider).valueOrNull ?? const <Baby>[];
    final active = ref.watch(activeBabyProvider).valueOrNull;
    if (active == null) return const SizedBox.shrink();
    final timers =
        ref.watch(_timersProvider).valueOrNull ?? const <CareEvent>[];
    final dark = theme.brightness == Brightness.dark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.inSheet ? l.babySwitch : l.babiesTitle,
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 6),
        Text(
          widget.inSheet ? l.babiesHint : l.babyProfileInfo,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        for (final baby in babies) ...[
          Builder(
            builder: (context) {
              final selected = baby.id == active.id;
              final label = _label(baby, babies, l);
              final events = timers.where((e) => e.babyId == baby.id);
              final info = [
                if (baby.birthDate != null)
                  DateFormat.yMMMd(l.localeName).format(baby.birthDate!),
                if (events.any((e) => e.type == 'sleep')) l.activeSleepTitle,
                for (final e in events.where((e) => e.type == 'feeding'))
                  CareLogDetails.fromJsonString(
                            e.detailsJson,
                          ).nursing?.paused ==
                          true
                      ? '${l.nursingTitle} · ${l.nursingPaused}'
                      : l.nursingTimerTitle,
              ];
              return Material(
                color: selected
                    ? (dark ? AppColors.nightCard : AppColors.sageMist)
                    : AppColors.cardSurface(theme.brightness),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20),
                  side: BorderSide(
                    color: selected
                        ? AppColors.accent(theme.brightness)
                        : theme.dividerColor,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: Key('baby_pick_${baby.id}'),
                  onTap: _busy ? null : () => _select(baby.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: dark
                              ? AppColors.nightLine
                              : AppColors.cream,
                          child: Text(
                            label.characters.first.toUpperCase(),
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(label, style: theme.textTheme.titleMedium),
                              if (info.isNotEmpty)
                                Text(
                                  info.join(' · '),
                                  style: theme.textTheme.bodySmall,
                                ),
                            ],
                          ),
                        ),
                        if (selected) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.accent(theme.brightness),
                            semanticLabel: l.babyActive,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          key: const Key('baby_add'),
          onPressed: _busy ? null : () => _add(active),
          icon: const Icon(Icons.add_rounded),
          label: Text(l.babyAdd),
        ),
      ],
    );
  }
}

class _AddBaby extends ConsumerStatefulWidget {
  const _AddBaby(this.active);
  final Baby active;
  @override
  ConsumerState<_AddBaby> createState() => _AddBabyState();
}

class _AddBabyState extends ConsumerState<_AddBaby> {
  final _name = TextEditingController();
  DateTime? _date;
  bool _preemie = false;
  bool _saving = false;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final date = await showDatePicker(
      context: context,
      initialDate: _date ?? DateTime.now(),
      firstDate: DateTime(1900),
      lastDate: DateTime.now().add(const Duration(days: 30)),
      helpText: AppL10n.of(context).settingsBabyBirthDateLabel,
    );
    if (mounted && date != null) setState(() => _date = date);
  }

  Future<void> _save() async {
    if (_saving) return;
    final l = AppL10n.of(context);
    if (_name.text.trim().isEmpty) {
      setState(() => _error = l.babyNameRequired);
      return;
    }
    setState(() => _saving = true);
    try {
      await ref
          .read(babyProfileActionsProvider)
          .add(name: _name.text.trim(), birthDate: _date, isPreemie: _preemie);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = l.settingsBabySaveFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final active = widget.active;
    final date = _date;
    return PopScope(
      canPop: !_saving,
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(l.babyAdd, style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(l.babyAddBody),
              const SizedBox(height: 20),
              TextField(
                key: const Key('baby_new_name'),
                controller: _name,
                enabled: !_saving,
                textCapitalization: TextCapitalization.words,
                maxLength: 120,
                decoration: InputDecoration(
                  labelText: l.settingsBabyNameLabel,
                  counterText: '',
                  errorText: _error,
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                key: const Key('baby_new_date'),
                onPressed: _saving ? null : _pickDate,
                icon: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(
                  date == null
                      ? l.settingsBabySetBirthDate
                      : DateFormat.yMMMMd(l.localeName).format(date),
                ),
              ),
              if (active.birthDate != null)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  key: const Key('baby_same_birthday'),
                  title: Text(l.babySameBirthday(_label(active, [active], l))),
                  value:
                      date != null &&
                      DateUtils.isSameDay(date, active.birthDate),
                  onChanged: _saving
                      ? null
                      : (v) => setState(
                          () => _date = v == true ? active.birthDate : null,
                        ),
                ),
              if (date != null && !DateUtils.isSameDay(date, active.birthDate))
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() => _date = null),
                  child: Text(l.settingsBabyClearBirthDate),
                ),
              SwitchListTile(
                key: const Key('baby_new_preemie'),
                contentPadding: EdgeInsets.zero,
                title: Text(l.settingsBabyPreterm),
                value: _preemie,
                onChanged: _saving ? null : (v) => setState(() => _preemie = v),
              ),
              const SizedBox(height: 10),
              FilledButton(
                key: const Key('baby_create'),
                onPressed: _saving ? null : _save,
                child: Text(
                  _saving ? l.settingsBabySaving : l.babyAddSave,
                  textAlign: TextAlign.center,
                ),
              ),
              TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: Text(l.commonCancel),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
