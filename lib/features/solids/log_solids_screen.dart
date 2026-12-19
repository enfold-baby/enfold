import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/database/database_provider.dart';
import '../baby/providers/active_baby_provider.dart';
import '../baby/widgets/baby_switcher.dart';
import '../logs/widgets/time_field.dart';
import '../today/models/care_log_details.dart';
import '../today/models/log_type.dart';
import '../today/providers/today_log_provider.dart';
import 'food_diary.dart';
import 'meal_choice.dart';
import 'solid_meal.dart';

class LogSolidsScreen extends ConsumerStatefulWidget {
  const LogSolidsScreen({super.key, this.logId});
  final String? logId;

  @override
  ConsumerState<LogSolidsScreen> createState() => _LogSolidsScreenState();
}

class _LogSolidsScreenState extends ConsumerState<LogSolidsScreen> {
  final _foodFocus = FocusNode();
  final _food = TextEditingController();
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();
  final _allergens = <FoodAllergen>{};
  var _observation = MealObservation.unrecorded;
  var _time = DateTime.now();
  String? _babyId;
  bool _more = false;
  bool _saving = false;
  bool _failed = false;
  bool get _editing => widget.logId != null;
  static const _common = 8;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final dao = ref.read(databaseProvider).careLogDao;
    try {
      final id = await dao.ensureDefaultBaby();
      if (_editing) {
        final row = await dao.getActiveLog(widget.logId!);
        if (!mounted) return;
        if (row == null ||
            row.babyId != id ||
            row.type != LogType.solids.apiType) {
          setState(() => _failed = true);
          return;
        }
        final meal = CareLogDetails.fromJsonString(row.detailsJson).meal;
        _time = row.occurredAt;
        _note.text = row.note;
        _food.text = meal?.food ?? '';
        _allergens.addAll(meal?.allergens ?? const {});
        _more = _allergens.any((tag) => tag.index >= _common);
        _observation = meal?.observation ?? MealObservation.unrecorded;
      }
      if (mounted) setState(() => _babyId = id);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _foodFocus.dispose();
    _food.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!_form.currentState!.validate()) {
      _foodFocus.requestFocus();
      return;
    }
    final l = AppL10n.of(context);
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _saving = true);
    try {
      final actions = ref.read(careLogActionsProvider);
      final dao = ref.read(databaseProvider).careLogDao;
      final details = CareLogDetails(
        meal: SolidMeal(
          food: _food.text.trim(),
          allergens: Set.unmodifiable(_allergens),
          observation: _observation,
        ),
      );
      final note = _note.text.trim();
      final time = _time;
      if (await dao.selectedBabyId() != _babyId) {
        throw StateError('Profile changed');
      }
      if (_editing) {
        final row = await dao.getActiveLog(widget.logId!);
        if (row == null ||
            row.babyId != _babyId ||
            row.type != LogType.solids.apiType) {
          throw StateError('Meal unavailable');
        }
        await actions.updateLogEntry(
          logId: row.id,
          type: LogType.solids,
          occurredAt: time,
          details: details,
          note: note,
        );
      } else {
        await actions.saveLog(
          forBabyId: _babyId,
          type: LogType.solids,
          occurredAt: time,
          details: details,
          note: note,
        );
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(_editing ? l.solidsUpdated : l.solidsLogged)),
        );
      Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(l.solidsError)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: AppColors.mutedText(theme.brightness),
    );
    final id = _babyId;
    final selected = ref.watch(activeBabyIdProvider).valueOrNull;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 20;
    final bar = AppBar(
      toolbarHeight: largeText ? 96 : kToolbarHeight,
      titleSpacing: 8,
      title: BabyContext(
        title: Text(
          _editing ? l.solidsEdit : l.solidsNew,
          maxLines: 2,
          softWrap: true,
        ),
      ),
    );
    if (_failed || (id != null && selected != null && selected != id)) {
      return Scaffold(
        appBar: bar,
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(l.logsLoadFailed),
        ),
      );
    }
    if (id == null || selected == null) {
      return Scaffold(
        appBar: bar,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    final recent = _editing
        ? null
        : ref.watch(foodDiaryProvider(id)).asData?.value.foods;
    final extraSelected = _allergens.any((tag) => tag.index >= _common);
    return Scaffold(
      appBar: bar,
      body: SafeArea(
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 28),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  focusNode: _foodFocus,
                  key: const Key('solids_food'),
                  controller: _food,
                  textCapitalization: TextCapitalization.sentences,
                  maxLength: SolidMeal.maxFoodLength,
                  decoration: InputDecoration(
                    labelText: l.solidsFood,
                    hintText: l.solidsHint,
                    hintMaxLines: 3,
                    errorMaxLines: 3,
                    floatingLabelBehavior: largeText
                        ? FloatingLabelBehavior.always
                        : FloatingLabelBehavior.auto,
                    counterText: '',
                    prefixIcon: largeText
                        ? null
                        : const Icon(Icons.rice_bowl_outlined),
                  ),
                  validator: (value) {
                    final food = value?.trim() ?? '';
                    if (food.isEmpty) return l.solidsRequired;
                    if (food.runes.length > SolidMeal.maxFoodLength) {
                      return l.solidsError;
                    }
                    return null;
                  },
                ),
                if (recent != null && recent.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(l.solidsRecent, style: muted),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final item in recent.values.take(4))
                        ActionChip(
                          key: ValueKey('recent_${item.last.id}'),
                          label: Text(
                            item.food,
                            overflow: TextOverflow.ellipsis,
                          ),
                          // Recipes vary. Never copy tags or a previous observation.
                          onPressed: () => _food.text = item.food,
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 18),
                Text(l.solidsTags, style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(l.solidsTagsHint, style: muted),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  children: [
                    for (final tag in FoodAllergen.values)
                      if (_more ||
                          tag.index < _common ||
                          _allergens.contains(tag))
                        MealChoice(
                          key: Key('allergen_${tag.name}'),
                          label: tag.label(l),
                          selected: _allergens.contains(tag),
                          onSelected: (checked) => setState(() {
                            if (checked) {
                              _allergens.add(tag);
                            } else {
                              _allergens.remove(tag);
                            }
                          }),
                        ),
                  ],
                ),
                if (!extraSelected || !_more)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: const Key('solids_more'),
                      onPressed: () => setState(() => _more = !_more),
                      icon: Icon(_more ? Icons.expand_less : Icons.expand_more),
                      label: Text(_more ? l.solidsLess : l.solidsMore),
                    ),
                  ),
                const SizedBox(height: 16),
                Text(l.solidsObservation, style: theme.textTheme.titleLarge),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 7,
                  runSpacing: 4,
                  children: [
                    for (final option in MealObservation.values)
                      MealChoice(
                        key: Key('observation_${option.name}'),
                        selected: _observation == option,
                        label: option.label(l),
                        onSelected: (_) =>
                            setState(() => _observation = option),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                TextField(
                  key: const Key('solids_note'),
                  controller: _note,
                  minLines: 2,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: l.commonNoteOptional,
                    floatingLabelBehavior: largeText
                        ? FloatingLabelBehavior.always
                        : FloatingLabelBehavior.auto,
                    hintMaxLines: 3,
                    hintText: _observation == MealObservation.possibleReaction
                        ? l.solidsNoteHint
                        : null,
                  ),
                ),
                const SizedBox(height: 16),
                TimeField(
                  label: l.commonTimeLabel,
                  value: _time,
                  onChanged: (time) {
                    if (mounted) setState(() => _time = time);
                  },
                ),
                const SizedBox(height: 12),
                Text(l.solidsDisclaimer, style: muted),
                const SizedBox(height: 22),
                FilledButton(
                  key: const Key('save_solids_log'),
                  onPressed: _saving ? null : _save,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.orchard,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(
                    _saving
                        ? l.commonSaving
                        : _editing
                        ? l.commonSaveChanges
                        : l.solidsSave,
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
