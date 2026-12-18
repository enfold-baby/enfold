import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/care_log_details.dart';
import '../models/log_type.dart';
import '../providers/today_log_provider.dart';

/// The DAO holds just this entry back from sync until the snackbar closes.
Future<void> saveQuickLogWithUndo(
  BuildContext context,
  WidgetRef ref, {
  required LogType type,
  required CareLogDetails details,
  required String confirmation,
  required String saveFailed,
  required String undoFailed,
}) async {
  final l10n = AppL10n.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final largeText = MediaQuery.textScalerOf(context).scale(14) > 20;
  var undoRequested = false;

  Future<bool> offerUndo() async {
    if (!messenger.mounted) return false;
    messenger.hideCurrentSnackBar();
    final bar = messenger.showSnackBar(
      SnackBar(
        content: Text(confirmation),
        duration: const Duration(seconds: 6),
        persist: false,
        actionOverflowThreshold: largeText ? 0 : null,
        action: SnackBarAction(
          label: l10n.commonUndo,
          textColor: AppColors.nightAccent,
          onPressed: () => undoRequested = true,
        ),
      ),
    );
    await bar.closed;
    return undoRequested;
  }

  try {
    await ref
        .read(careLogActionsProvider)
        .saveLog(
          type: type,
          occurredAt: DateTime.now(),
          details: details,
          offerUndo: offerUndo,
        );
  } catch (_) {
    if (!messenger.mounted) return;
    messenger.showSnackBar(
      SnackBar(content: Text(undoRequested ? undoFailed : saveFailed)),
    );
  }
}
