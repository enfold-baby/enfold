import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/datetime/clock_format.dart';
import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../logs/providers/logs_providers.dart';
import '../../logs/widgets/active_sleep_banner.dart';
import '../../settings/providers/awake_time_providers.dart';
import '../../settings/providers/time_format_providers.dart';
import '../models/awake_window.dart';
import '../providers/today_log_provider.dart';

/// Start a sleep from Today, alongside the awake timer when available.
class AwakeTimeBanner extends ConsumerStatefulWidget {
  const AwakeTimeBanner({super.key, required this.now});

  final DateTime now;

  @override
  ConsumerState<AwakeTimeBanner> createState() => _AwakeTimeBannerState();
}

class _AwakeTimeBannerState extends ConsumerState<AwakeTimeBanner> {
  bool _startingSleep = false;

  Future<void> _startSleep() async {
    final sleepState = ref.read(openSleepProvider).asData;
    if (_startingSleep || sleepState == null || sleepState.value != null) {
      return;
    }

    // Keep the button disabled until Today replaces it with the wake button.
    // The local write can finish before the sleep stream delivers the change.
    setState(() => _startingSleep = true);
    try {
      await ref.read(careLogActionsProvider).startSleepNow();
    } catch (_) {
      if (!mounted) return;
      setState(() => _startingSleep = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppL10n.of(context).sleepStartFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(showAwakeTimeProvider).valueOrNull ?? false;
    final sleeps = ref.watch(recentSleepsProvider).valueOrNull ?? const [];
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final now = widget.now;
    final window = enabled ? AwakeWindow.fromSleeps(sleeps, now: now) : null;
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final l10n = AppL10n.of(context);
    final startButton = FilledButton.icon(
      key: const Key('fell_asleep_button'),
      onPressed: _startingSleep ? null : _startSleep,
      style: FilledButton.styleFrom(
        backgroundColor: isDark
            ? AppColors.readableInk(AppColors.sleepBlue, brightness)
            : Color.lerp(AppColors.sleepBlue, AppColors.night, 0.25),
        foregroundColor: isDark ? AppColors.night : AppColors.cream,
        padding: const EdgeInsets.symmetric(horizontal: 16),
      ),
      icon: const Icon(Icons.bedtime_rounded, size: 18),
      label: Text(l10n.sleepFellAsleep),
    );
    if (window == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 16),
        child: startButton,
      );
    }

    final ink = AppColors.readableInk(AppColors.medicationAmber, brightness);
    // Amber on its own tint is about 2:1 in light mode, so text uses bark
    // and the icon a deeper amber there.
    final titleInk = isDark ? ink : AppColors.bark;
    final iconInk = isDark
        ? ink
        : Color.lerp(AppColors.medicationAmber, AppColors.bark, 0.45)!;
    final elapsed = formatSleepElapsed(l10n, window.wokeAt, now);
    final title = elapsed == l10n.elapsedJustNow
        ? l10n.awakeJustWokeUp
        : l10n.awakeFor(elapsed);
    final since = ClockFormat.formatTime(window.wokeAt, use24Hour: use24Hour);

    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Container(
        key: const Key('awake_time_banner'),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: ink.withValues(alpha: isDark ? 0.16 : 0.12),
          borderRadius: BorderRadius.circular(16),
        ),
        child: OverflowBar(
          alignment: MainAxisAlignment.spaceBetween,
          spacing: 8,
          overflowSpacing: 8,
          overflowAlignment: OverflowBarAlignment.end,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.wb_sunny_outlined, color: iconInk),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.nunito(
                          fontWeight: FontWeight.w800,
                          color: titleInk,
                        ),
                      ),
                      Text(
                        l10n.awakeSince(since),
                        style: GoogleFonts.nunito(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.mutedText(brightness),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            startButton,
          ],
        ),
      ),
    );
  }
}
