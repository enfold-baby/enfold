import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../settings/providers/time_format_providers.dart';
import '../../today/models/care_log_entry.dart';
import '../../today/models/log_type.dart';

class LogEntryTile extends ConsumerWidget {
  const LogEntryTile({
    super.key,
    required this.entry,
    required this.useImperial,
    this.isSignedIn = false,
    this.showAttribution = false,
    this.currentUserId,
    this.onTap,
  });

  final CareLogEntry entry;
  final bool useImperial;
  final bool isSignedIn;
  final bool showAttribution;
  final String? currentUserId;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final use24Hour = ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final time = entry.listTimeLabel(use24Hour: use24Hour);
    final sync = !entry.pendingSync
        ? l10n.syncStatusSynced
        : isSignedIn
            ? l10n.syncStatusWillSync
            : l10n.syncStatusOnDevice;
    final meal = entry.type == LogType.solids ? entry.details.meal : null;
    final detail = meal == null
        ? entry.detailSummary(l10n, useImperial: useImperial)
        : [
            meal.summary(l10n, includeFood: false),
            entry.note,
          ].where((part) => part.isNotEmpty).join(' · ');
    final loggedBy = entry.loggedByLabel(
      l10n,
      currentUserId: currentUserId,
      showAttribution: showAttribution,
    );
    final parts = <String>[time];
    if (detail != null && detail.isNotEmpty) parts.add(detail);
    if (loggedBy != null) parts.add(loggedBy);
    parts.add(sync);
    final subtitle = parts.join(' · ');
    final title = switch (entry.type) {
      LogType.medication
          when entry.details.medicationName != null &&
              entry.details.medicationName!.isNotEmpty =>
        entry.details.medicationName!,
      LogType.solids => meal?.food ?? l10n.logTypeSolids,
      LogType.pumping => l10n.logEntryPumping,
      LogType.tummyTime => l10n.logEntryTummyTime,
      _ => entry.type.label(l10n),
    };

    return ListTile(
      key: Key('log_entry_${entry.id}'),
      onTap: onTap,
      tileColor: isDark ? AppColors.nightElevated : Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isDark
              ? AppColors.nightLine
              : AppColors.bark.withValues(alpha: 0.08),
        ),
      ),
      leading: CircleAvatar(
        backgroundColor: entry.type.color,
        child: Icon(entry.type.icon, color: AppColors.cream, size: 20),
      ),
      title: Text(
        title,
        style: GoogleFonts.nunito(fontWeight: FontWeight.w800),
      ),
      subtitle: Text(
        subtitle,
        style: GoogleFonts.nunito(color: AppColors.mutedText(Theme.of(context).brightness)),
      ),
    );
  }
}