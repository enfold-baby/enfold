import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/router/app_router.dart';
import '../../core/theme/app_colors.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/auth/auth_providers.dart';
import '../../services/database/database_provider.dart';
import '../../services/sync/sync_providers.dart';
import '../../services/sync/sync_service.dart';
import '../../services/updates/update_controller.dart';
import '../../widgets/bloom_brand_mark.dart';
import '../../widgets/sync_refresh.dart';
import '../../widgets/bloom_illustrations.dart';
import '../../widgets/bloom_section_header.dart';
import '../../widgets/bloom_surface.dart';
import '../../widgets/care_surface_host.dart';
import '../../widgets/store_update_notice.dart';
import '../logs/providers/logs_providers.dart';
import '../logs/widgets/active_nursing_banner.dart';
import '../logs/widgets/active_sleep_banner.dart';
import '../logs/widgets/nursing_timer_button.dart';
import '../growth/providers/growth_providers.dart';
import '../pregnancy/pregnancy_week_calculator.dart';
import '../pregnancy/providers/pregnancy_providers.dart';
import '../logs/widgets/log_entry_actions.dart';
import '../logs/widgets/log_entry_tile.dart';
import '../medication/providers/medication_providers.dart';
import '../medication/providers/medication_routine_providers.dart';
import '../medication/widgets/medication_entry_card.dart';
import '../partner/providers/handover_providers.dart';
import '../partner/providers/partner_providers.dart';
import '../partner/widgets/gentle_nudge_banner.dart';
import '../partner/widgets/partner_handover.dart';
import '../pumping/providers/pumping_providers.dart';
import '../settings/providers/time_format_providers.dart';
import '../settings/providers/units_providers.dart';
import '../settings/widgets/export_section.dart';
import '../tummy_time/providers/tummy_time_providers.dart';
import 'models/care_log_entry.dart';
import 'models/last_log_summary.dart';
import 'models/log_type.dart';
import 'models/today_summary.dart';
import 'providers/today_log_provider.dart';
import 'widgets/activity_entry_card.dart';
import 'widgets/awake_time_banner.dart';
import 'widgets/growth_entry_card.dart';
import 'widgets/quick_bottle_button.dart';
import 'widgets/quick_diaper_button.dart';
import 'widgets/quick_log_tile.dart';
import 'widgets/today_summary_cards.dart';

class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key});

  static String greetingForHour(AppL10n l10n, int hour) {
    if (hour >= 5 && hour < 12) return l10n.todayGreetingMorning;
    if (hour >= 12 && hour < 17) return l10n.todayGreetingAfternoon;
    if (hour >= 17 && hour < 22) return l10n.todayGreetingEvening;
    return l10n.todayGreetingNight;
  }

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  String? _autoSyncedUser;
  LogType? _dismissedNudgeType;

  late final Timer _ticker;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(minutes: 1), (_) => _refreshTimes());
    _lifecycle = AppLifecycleListener(onResume: _refreshTimes);
  }

  void _refreshTimes() => setState(() {});

  @override
  void dispose() {
    _ticker.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  void _openLogList(BuildContext context, LogType type) {
    context.go(AppRoutes.logList(type));
  }

  void _openLogForm(BuildContext context, LogType type) {
    context.push(AppRoutes.logForm(type));
  }

  @override
  Widget build(BuildContext context) {
    final logsAsync = ref.watch(todayLogProvider);
    final session = ref.watch(authSessionProvider).valueOrNull;
    final isSignedIn = session != null;
    final lastSync = ref.watch(lastSyncResultProvider);

    if (session != null && _autoSyncedUser != session.user.id) {
      _autoSyncedUser = session.user.id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _autoSyncedUser != session.user.id) return;
        ref.read(syncActionsProvider).syncIfSignedIn();
      });
    }
    if (!isSignedIn) _autoSyncedUser = null;

    final useImperial =
        ref.watch(useImperialUnitsProvider).valueOrNull ?? false;
    final growthMeasurements =
        ref.watch(growthMeasurementsProvider).valueOrNull ?? const [];
    final milestoneStatuses =
        ref.watch(milestoneStatusesProvider).valueOrNull ?? const [];
    final milestonesAchieved = milestoneStatuses
        .where((status) => status.isAchieved)
        .length;
    final medicationLogs =
        ref.watch(todayMedicationLogsProvider).valueOrNull ?? const [];
    final medicationRoutines =
        ref.watch(medicationRoutinesProvider).valueOrNull ?? const [];
    final use24Hour =
        ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final tummyLogs = ref.watch(todayTummyLogsProvider).valueOrNull ?? const [];
    final pumpingLogs =
        ref.watch(todayPumpingLogsProvider).valueOrNull ?? const [];
    final partnerNudge = ref.watch(partnerNudgeProvider).valueOrNull;
    final nursing = ref.watch(openNursingProvider);
    final openFeed = nursing.valueOrNull;
    final showPartnerNudge =
        partnerNudge != null &&
        partnerNudge.type != _dismissedNudgeType &&
        !(openFeed != null && partnerNudge.type == LogType.feed);
    final showAttribution = isSignedIn;
    final now = DateTime.now();
    final handoverData = isSignedIn ? ref.watch(handoverProvider) : null;
    final handover = handoverData?.at(now);
    final hasUpdates = handover != null && handover.unread.isNotEmpty;
    final expecting = ref.watch(isExpectingProvider);
    final pregnancy = ref.watch(pregnancyProfileProvider).valueOrNull;
    final sleepState = ref.watch(openSleepProvider);
    final openSleep = sleepState.valueOrNull;
    final canCheckUpdates =
        sleepState.asData != null &&
        openSleep == null &&
        nursing.asData != null &&
        openFeed == null &&
        ref.watch(careWritesProvider) == 0 &&
        ref.watch(onboardedAtLaunchProvider).valueOrNull == true &&
        CareSurfaceStatus.idleOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        ModalRoute.isCurrentOf(context) == true;
    if (canCheckUpdates) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(ref.read(updateNoticeProvider.notifier).checkIfDue());
      });
    }
    final showUpdate = canCheckUpdates && ref.watch(updateNoticeProvider);
    final l10n = AppL10n.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const BloomBrandMark(size: 30, showBackdrop: false),
            const SizedBox(width: 8),
            Text('Enfold', style: Theme.of(context).textTheme.titleLarge),
          ],
        ),
        actions: [
          if (handoverData != null)
            IconButton(
              key: const Key('partner_handover_button'),
              tooltip: hasUpdates
                  ? '${l10n.handoverTitle} · ${l10n.todaySyncPartnerLogs(handover.unread.length)}'
                  : l10n.handoverTitle,
              icon: Badge(
                isLabelVisible: hasUpdates,
                backgroundColor: AppColors.bloomDeep,
                child: const Icon(Icons.people_outline_rounded),
              ),
              onPressed: () => showPartnerHandover(context, handoverData.access),
            ),
          IconButton.filledTonal(
            key: const Key('export_pdf_app_bar'),
            tooltip: l10n.todaySharePdfTooltip,
            onPressed: () => _exportPdf(context, ref),
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: SafeArea(
        child: SyncRefresh(
          indicatorKey: const Key('today_pull_to_refresh'),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              if (hasUpdates)
                PartnerHandoverCard(
                  handover: handover,
                  access: handoverData!.access,
                )
              else
                _TodayHero(
                  greeting: TodayScreen.greetingForHour(l10n, now.hour),
                  syncCopy: !isSignedIn
                      ? null
                      : handoverData?.access.cached == true
                          ? l10n.todaySyncNeedsAttention
                          : _partnerSyncCopy(l10n, lastSync),
                ),
              if (openFeed != null) ...[
                const SizedBox(height: 16),
                ActiveNursingBanner(entry: openFeed),
              ],
              if (openSleep != null) ...[
                const SizedBox(height: 16),
                ActiveSleepBanner(
                  entry: openSleep,
                  onWakeUp: () async {
                    await ref
                        .read(careLogActionsProvider)
                        .wakeFromSleep(openSleep.id);
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        SnackBar(content: Text(l10n.commonWakeUpLogged)),
                      );
                  },
                  onAdjustStart: () => context.push(
                    AppRoutes.logEdit(LogType.sleep, openSleep.id),
                  ),
                ),
              ] else if (sleepState.asData != null)
                AwakeTimeBanner(now: now),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      alignment: Alignment.centerLeft,
                      fit: BoxFit.scaleDown,
                      child: Text(
                        l10n.todayQuickActionsTitle,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  const QuickBottleButton(),
                ],
              ),
              Text(
                l10n.todayQuickActionsSubtitle,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.mutedText(Theme.of(context).brightness),
                ),
              ),
              const SizedBox(height: 8),
              _quickActionGrid(
                now,
                useImperial: useImperial,
                canStartTimer: nursing.hasValue && openFeed == null,
              ),
              if (showUpdate) const StoreUpdateNotice(),
              if (expecting && pregnancy?.dueDate != null) ...[
                const SizedBox(height: 18),
                _PregnancyShortcutCard(
                  dueDate: pregnancy!.dueDate!,
                  onTap: () => context.push(AppRoutes.pregnancy),
                ),
              ],
              const SizedBox(height: 28),
              logsAsync.when(
                loading: () => const SizedBox(
                  height: 132,
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (_, _) => const SizedBox.shrink(),
                data: (logs) {
                  final entries = [
                    ...logs,
                    if (openSleep != null &&
                        !logs.any((entry) => entry.id == openSleep.id))
                      openSleep,
                  ];
                  return TodaySummaryCards(
                    summary: TodaySummary.fromEntries(entries),
                  );
                },
              ),
              if (showPartnerNudge) ...[
                const SizedBox(height: 18),
                GentleNudgeBanner(
                  nudge: partnerNudge,
                  onDismiss: () =>
                      setState(() => _dismissedNudgeType = partnerNudge.type),
                ),
              ],
              const SizedBox(height: 28),
              BloomSectionHeader(
                title: l10n.todayRecentTitle,
                subtitle: l10n.todayRecentSubtitle,
              ),
              const SizedBox(height: 12),
              ..._recentLogSection(
                l10n: l10n,
                logsAsync: logsAsync,
                isSignedIn: isSignedIn,
                useImperial: useImperial,
                showAttribution: showAttribution,
                currentUserId: session?.user.id,
              ),
              const SizedBox(height: 30),
              BloomSectionHeader(
                title: l10n.todayMoreCareTitle,
                subtitle: l10n.todayMoreCareSubtitle,
              ),
              const SizedBox(height: 12),
              GrowthEntryCard(
                latestMeasurement: growthMeasurements.isEmpty
                    ? null
                    : growthMeasurements.first,
                milestonesAchieved: milestonesAchieved,
                useImperial: useImperial,
                onTap: () => context.push(AppRoutes.growth),
              ),
              const SizedBox(height: 14),
              MedicationEntryCard(
                todayLogs: medicationLogs,
                routines: medicationRoutines,
                use24Hour: use24Hour,
                onTap: () => context.push(AppRoutes.logMedication),
                onAdd: () => context.push(AppRoutes.logMedicationAdd),
                onGive: (routine) async {
                  await ref
                      .read(medicationRoutineActionsProvider)
                      .giveNow(routine);
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context)
                    ..hideCurrentSnackBar()
                    ..showSnackBar(
                      SnackBar(
                        content: Text(l10n.todayRoutineLogged(routine.name)),
                      ),
                    );
                },
              ),
              const SizedBox(height: 14),
              ActivityEntryCard(
                tummyLogs: tummyLogs,
                pumpingLogs: pumpingLogs,
                useImperial: useImperial,
                onTapTummy: () => context.push(AppRoutes.logTummy),
                onTapPumping: () => context.push(AppRoutes.logPumping),
                onAddTummy: () => context.push(AppRoutes.logTummyAdd),
                onAddPumping: () => context.push(AppRoutes.logPumpingAdd),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickActionGrid(
    DateTime now, {
    required bool useImperial,
    required bool canStartTimer,
  }) {
    Widget tile(LogType type) {
      final last = type == LogType.medication
          ? null
          : ref.watch(lastCompletedLogProvider(type)).valueOrNull;
      final summary = last == null
          ? null
          : LastLogSummary.fromEntry(
              last,
              AppL10n.of(context),
              now: now,
              useImperial: useImperial,
            );
      return Expanded(
        child: QuickLogTile(
          key: type == LogType.medication
              ? const Key('log_medication_quick')
              : Key('log_${type.formSegment}'),
          type: type,
          color: type.color,
          supportingText: summary?.when,
          detailText: summary?.detail,
          trailing: switch (type) {
            LogType.feed when canStartTimer => const NursingTimerButton(),
            LogType.diaper => const QuickDiaperButton(),
            _ => null,
          },
          onTap: () => _openLogList(context, type),
          onLongPress: () => _openLogForm(context, type),
        ),
      );
    }

    Widget tileRow(LogType first, LogType second) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [tile(first), const SizedBox(width: 12), tile(second)],
      ),
    );

    return Column(
      key: const Key('today_quick_actions_heading'),
      children: [
        tileRow(LogType.feed, LogType.diaper),
        const SizedBox(height: 12),
        tileRow(LogType.sleep, LogType.medication),
      ],
    );
  }

  List<Widget> _recentLogSection({
    required AppL10n l10n,
    required AsyncValue<List<CareLogEntry>> logsAsync,
    required bool isSignedIn,
    required bool useImperial,
    required bool showAttribution,
    required String? currentUserId,
  }) {
    return logsAsync.when(
      loading: () => [
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ],
      error: (error, _) => [
        _RecentPlaceholder(
          icon: Icons.cloud_off_outlined,
          title: l10n.todayRecentRestingTitle,
          message: l10n.todayRecentRestingMessage,
        ),
      ],
      data: (logs) {
        if (logs.isEmpty) {
          return [
            _RecentPlaceholder(
              key: const Key('empty_logs'),
              icon: Icons.nights_stay_outlined,
              title: l10n.todayQuietStartTitle,
              message: l10n.todayQuietStartMessage,
            ),
          ];
        }

        return [
          for (final entry in logs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: LogEntryTile(
                entry: entry,
                useImperial: useImperial,
                isSignedIn: isSignedIn,
                showAttribution: showAttribution,
                currentUserId: currentUserId,
                onTap: () => showLogEntryActions(context, ref, entry),
              ),
            ),
        ];
      },
    );
  }

  Future<void> _exportPdf(BuildContext context, WidgetRef ref) async {
    final l10n = AppL10n.of(context);
    final confirmed = await confirmVisitPdfExport(context);
    if (!confirmed || !context.mounted) return;
    try {
      final db = ref.read(databaseProvider);
      final babyId = await db.careLogDao.ensureDefaultBaby();
      final baby = await db.careLogDao.getBaby(babyId);
      final events = await db.careLogDao.getLogsForLastDays(babyId, 7);
      final useImperial = await ref.read(useImperialUnitsProvider.future);
      final use24Hour = await ref.read(use24HourTimeProvider.future);
      final pdfService = ref.read(visitPdfServiceProvider);
      final bytes = await pdfService.buildSevenDaySummary(
        l10n: l10n,
        babyName: baby?.name ?? l10n.commonBabyFallbackName,
        events: events,
        generatedAt: DateTime.now(),
        useImperialUnits: useImperial,
        use24HourTime: use24Hour,
      );
      if (!context.mounted) return;
      await shareVisitPdf(bytes);
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(l10n.commonPdfFailed)),
        );
    }
  }

  String _partnerSyncCopy(AppL10n l10n, SyncResult? lastSync) {
    if (lastSync == null) return l10n.todaySyncing;
    if (!lastSync.ok) return l10n.todaySyncNeedsAttention;
    // The sync count includes growth records and our own entries. Only the
    // handover knows which partner entries are actually new to this user.
    return l10n.todaySyncUpToDate;
  }
}

class _TodayHero extends StatelessWidget {
  const _TodayHero({required this.greeting, this.syncCopy});

  final String greeting;
  final String? syncCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final isDark = brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 16, 22),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [AppColors.nightElevated, AppColors.nightCard]
              : [AppColors.sageMist, AppColors.bloomMist],
        ),
        borderRadius: BorderRadius.circular(30),
        border: Border.all(
          color: isDark
              ? AppColors.nightLine
              : Colors.white.withValues(alpha: 0.85),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  greeting.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: isDark ? AppColors.nightAccent : AppColors.sageDeep,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  AppL10n.of(context).todayReassurance,
                  style: theme.textTheme.headlineMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  AppL10n.of(context).todayTagline,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.mutedText(brightness),
                  ),
                ),
                if (syncCopy != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    key: const Key('partner_sync_status'),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.cardSurface(
                        brightness,
                      ).withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.sync_rounded,
                          color: AppColors.accent(brightness),
                          size: 15,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            syncCopy!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: AppColors.mutedText(brightness),
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: SizedBox(
              width: 104,
              height: 116,
              child: Image.asset(
                BloomIllustrations.familyCare,
                fit: BoxFit.cover,
                alignment: Alignment.center,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentPlaceholder extends StatelessWidget {
  const _RecentPlaceholder({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;

    return BloomSurface(
      color: AppColors.softSurface(brightness),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              color: AppColors.sage.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: AppColors.accent(brightness)),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: AppColors.mutedText(brightness),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PregnancyShortcutCard extends StatelessWidget {
  const _PregnancyShortcutCard({required this.dueDate, required this.onTap});

  final DateTime dueDate;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final week = pregnancyWeekFromDueDate(dueDate, DateTime.now());
    final l10n = AppL10n.of(context);
    final subtitle = week == null
        ? l10n.todayPregnancyNoWeek
        : l10n.todayPregnancyWeek(week);

    return Material(
      key: const Key('today_pregnancy_card'),
      color: AppColors.bloom.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              const Icon(Icons.favorite, color: AppColors.bloom),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l10n.todayPregnancyTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.mutedText(Theme.of(context).brightness),
                          ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
