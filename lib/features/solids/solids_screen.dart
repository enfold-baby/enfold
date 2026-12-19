import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/sync/sync_providers.dart';
import '../../widgets/sync_refresh.dart';
import '../baby/providers/active_baby_provider.dart';
import '../baby/widgets/baby_switcher.dart';
import '../logs/widgets/paginated_log_list.dart';
import '../today/models/log_type.dart';
import '../today/providers/today_log_provider.dart';
import 'food_diary.dart';
import 'meal_choice.dart';
import 'solid_meal.dart';

class SolidsScreen extends ConsumerWidget {
  const SolidsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(activeBabyIdProvider).asData?.value;
    final l = AppL10n.of(context);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        title: Text(l.logTypeSolids),
        actions: const [BabySwitcher()],
      ),
      floatingActionButton: FloatingActionButton(
        key: const Key('add_solids_log'),
        tooltip: l.solidsNew,
        backgroundColor: AppColors.orchard,
        foregroundColor: Colors.white,
        onPressed: id == null
            ? null
            : () => context.push(AppRoutes.logSolidsAdd),
        child: const Icon(Icons.add),
      ),
      body: SafeArea(
        child: id == null
            ? const Center(child: CircularProgressIndicator())
            : _Diary(key: ValueKey(id), babyId: id),
      ),
    );
  }
}

class _Diary extends ConsumerStatefulWidget {
  const _Diary({required super.key, required this.babyId});
  final String babyId;

  @override
  ConsumerState<_Diary> createState() => _DiaryState();
}

class _DiaryState extends ConsumerState<_Diary> {
  final _query = TextEditingController();
  String? _food;
  FoodAllergen? _allergen;
  bool _reactions = false;

  @override
  void initState() {
    super.initState();
    // A first or last logged date can depend on an older partner edit.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(ref.read(syncActionsProvider).ensureFullHistory());
      }
    });
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _query.clear();
      _food = null;
      _allergen = null;
      _reactions = false;
    });
  }

  Future<void> _index(FoodDiary diary, {required bool tags}) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final selected = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _Index(diary: diary, tags: tags),
    );
    if (!mounted || selected == null) return;
    setState(() {
      _query.clear();
      _food = tags ? null : selected;
      _allergen = tags ? FoodAllergen.values.byName(selected) : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final state = ref.watch(foodDiaryProvider(widget.babyId));
    final diary = state.asData?.value;
    if (diary == null) {
      return Center(
        child: state.hasError
            ? Text(l.logsLoadFailed)
            : const CircularProgressIndicator(),
      );
    }
    final food = diary.foods[_food];
    final filtered =
        _food != null ||
        _allergen != null ||
        _reactions ||
        _query.text.isNotEmpty;
    final meals = diary.filter(
      search: _query.text,
      food: _food,
      allergen: _allergen,
      reactions: _reactions,
    );
    return SyncRefresh(
      fullHistory: true,
      child: ListView(
        key: ValueKey('diary_${widget.babyId}'),
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 100),
        physics: const AlwaysScrollableScrollPhysics(),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          Text(l.solidsTitle, style: theme.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(l.solidsIntro, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  MediaQuery.textScalerOf(context).scale(14) * 11 >
                  (constraints.maxWidth - 10) / 2;
              final foods = _IndexButton(
                key: const Key('solids_foods'),
                title: l.solidsFoods,
                count: diary.foods.length,
                icon: Icons.rice_bowl_outlined,
                onTap: () => _index(diary, tags: false),
                stacked: stacked,
              );
              final tags = _IndexButton(
                key: const Key('solids_allergens'),
                title: l.solidsAllergens,
                count: diary.allergens.length,
                icon: Icons.sell_outlined,
                onTap: () => _index(diary, tags: true),
                stacked: stacked,
              );
              if (stacked) {
                return Column(
                  children: [foods, const SizedBox(height: 8), tags],
                );
              }
              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: foods),
                    const SizedBox(width: 10),
                    Expanded(child: tags),
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 22),
          Text(l.solidsHistory, style: theme.textTheme.titleLarge),
          const SizedBox(height: 12),
          if (diary.meals.isNotEmpty || filtered) ...[
            TextField(
              key: const Key('solids_search'),
              controller: _query,
              decoration: InputDecoration(
                hintText: l.solidsSearch,
                hintMaxLines: 2,
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _query.text.isEmpty
                    ? null
                    : IconButton(
                        onPressed: () => setState(_query.clear),
                        tooltip: l.commonClear,
                        icon: const Icon(Icons.close),
                      ),
              ),
              onChanged: (_) => setState(() => _food = null),
            ),
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                if (_allergen != null)
                  MealChoice(
                    key: const Key('solids_tag_filter'),
                    label: _allergen!.label(l),
                    selected: true,
                    onSelected: (_) => setState(() => _allergen = null),
                  ),
                if (_food != null)
                  MealChoice(
                    key: const Key('solids_food_filter'),
                    label: food?.food ?? _food!,
                    selected: true,
                    onSelected: (_) => setState(() => _food = null),
                  ),
                MealChoice(
                  key: const Key('solids_reactions'),
                  label: l.solidsReactionFilter,
                  selected: _reactions,
                  onSelected: (checked) => setState(() => _reactions = checked),
                ),
                if (filtered)
                  TextButton(
                    key: const Key('solids_clear'),
                    onPressed: _reset,
                    child: Text(l.solidsClear),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          PaginatedLogList(
            logsAsync: AsyncData(meals),
            emptyMessage: filtered ? l.solidsNoMatch : l.solidsEmpty,
          ),
          if (diary.meals.isEmpty && !filtered) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.push(AppRoutes.logSolidsAdd),
              icon: const Icon(Icons.add),
              label: Text(l.solidsNew),
            ),
          ],
          const SizedBox(height: 14),
          Text(
            l.solidsDisclaimer,
            style: theme.textTheme.bodySmall?.copyWith(
              color: AppColors.mutedText(theme.brightness),
            ),
          ),
        ],
      ),
    );
  }
}

class _IndexButton extends StatelessWidget {
  const _IndexButton({
    required super.key,
    required this.title,
    required this.count,
    required this.stacked,
    required this.icon,
    required this.onTap,
  });
  final String title;
  final int count;
  final bool stacked;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.brightness == Brightness.dark
          ? AppColors.nightCard
          : icon == Icons.rice_bowl_outlined
          ? AppColors.sageMist
          : AppColors.amberMist,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: stacked
              ? Row(
                  children: [
                    Icon(icon),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(title, style: theme.textTheme.titleSmall),
                    ),
                    Text('$count', style: theme.textTheme.titleLarge),
                    const Icon(Icons.chevron_right),
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon),
                        const Spacer(),
                        const Icon(Icons.chevron_right),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text('$count', style: theme.textTheme.headlineMedium),
                    Text(title, style: theme.textTheme.titleSmall),
                  ],
                ),
        ),
      ),
    );
  }
}

class _Index extends StatelessWidget {
  const _Index({required this.diary, required this.tags});
  final FoodDiary diary;
  final bool tags;

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final date = DateFormat.yMMMd(l.localeName);
    final foods = diary.foods.entries.toList();
    // Entries with tagged meals first. An empty category only means no logs.
    final groups = [
      ...diary.allergens.keys,
      ...FoodAllergen.values.where((tag) => !diary.allergens.containsKey(tag)),
    ];
    final length = tags ? groups.length : foods.length;
    return SafeArea(
      top: false,
      child: FractionallySizedBox(
        heightFactor: .78,
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          itemCount: length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tags ? l.solidsAllergens : l.solidsFoods,
                      style: theme.textTheme.titleLarge,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      tags
                          ? l.solidsGroupHint
                          : foods.isEmpty
                          ? l.solidsEmpty
                          : l.solidsTotalFoods(foods.length),
                    ),
                  ],
                ),
              );
            }
            final i = index - 1;
            final record = tags ? diary.allergens[groups[i]] : foods[i].value;
            final key = tags ? groups[i].name : foods[i].key;
            final title = tags ? groups[i].label(l) : foods[i].value.food;
            return ListTile(
              key: Key('solids_index_$key'),
              contentPadding: EdgeInsets.zero,
              title: Text(title, style: theme.textTheme.titleMedium),
              subtitle: Text(
                record == null
                    ? l.solidsNotLogged
                    : [
                        l.solidsCount(record.count),
                        l.solidsFirst(date.format(record.first.loggedAt)),
                        if (record.count > 1)
                          l.solidsLast(date.format(record.last.loggedAt)),
                      ].join(' · '),
              ),
              trailing: record == null ? null : const Icon(Icons.chevron_right),
              onTap: record == null ? null : () => Navigator.pop(context, key),
            );
          },
        ),
      ),
    );
  }
}

/// Today stays compact for families who have not started logging solids.
class SolidsEntryCard extends ConsumerWidget {
  const SolidsEntryCard({super.key, required this.use24Hour});
  final bool use24Hour;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppL10n.of(context);
    final last = ref
        .watch(lastCompletedLogProvider(LogType.solids))
        .asData
        ?.value;
    final theme = Theme.of(context);
    return Material(
      color: AppColors.cardSurface(theme.brightness),
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: const Key('today_solids'),
        onTap: () => context.push(AppRoutes.logSolids),
        leading: const CircleAvatar(
          backgroundColor: AppColors.orchard,
          foregroundColor: Colors.white,
          child: Icon(Icons.rice_bowl_outlined),
        ),
        title: Text(l.solidsTitle, style: theme.textTheme.titleMedium),
        subtitle: last == null
            ? null
            : Text(
                [
                  last.listTimeLabel(
                    locale: l.localeName,
                    use24Hour: use24Hour,
                  ),
                  last.details.meal?.food ?? l.logTypeSolids,
                ].join(' · '),
              ),
        trailing: IconButton(
          key: const Key('today_add_solids'),
          tooltip: l.solidsNew,
          onPressed: () => context.push(AppRoutes.logSolidsAdd),
          icon: const Icon(Icons.add_circle_outline),
        ),
      ),
    );
  }
}
