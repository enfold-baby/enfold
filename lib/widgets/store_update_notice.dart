import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/theme/app_colors.dart';
import '../l10n/generated/app_localizations.dart';
import '../services/updates/store_updates.dart';
import '../services/updates/update_controller.dart';
import 'bloom_surface.dart';

class StoreUpdateNotice extends StatelessWidget {
  const StoreUpdateNotice({super.key, this.onOpened});

  /// Settings supplies this callback and keeps its check button in place.
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final ink = AppColors.readableInk(AppColors.sageDeep, theme.brightness);
    final l10n = AppL10n.of(context);
    return BloomSurface(
      key: const Key('store_update_notice'),
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
      color: dark ? AppColors.nightCard : AppColors.sageMist,
      borderColor: ink.withValues(alpha: 0.18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.system_update_alt_rounded, color: ink, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.updateTitle,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(l10n.updateBody, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
          _UpdateActions(onOpened: onOpened),
        ],
      ),
    );
  }
}

class _UpdateActions extends ConsumerStatefulWidget {
  const _UpdateActions({required this.onOpened});
  final VoidCallback? onOpened;

  @override
  ConsumerState<_UpdateActions> createState() => _UpdateActionsState();
}

class _UpdateActionsState extends ConsumerState<_UpdateActions> {
  bool _opening = false;
  bool _failed = false;

  Future<void> _open() async {
    setState(() {
      _opening = true;
      _failed = false;
    });
    final opened = await ref.read(updateNoticeProvider.notifier).openStore();
    if (!mounted) return;
    setState(() {
      _opening = false;
      _failed = !opened;
    });
    if (opened) widget.onOpened?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.sageDeep,
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
              ),
              onPressed: _opening ? null : _open,
              child: Text(l10n.updateOpen, textAlign: TextAlign.center),
            ),
            if (widget.onOpened == null)
              TextButton(
                onPressed: _opening
                    ? null
                    : ref.read(updateNoticeProvider.notifier).remindLater,
                child: Text(l10n.updateLater, textAlign: TextAlign.center),
              ),
          ],
        ),
        if (_failed)
          Semantics(liveRegion: true, child: Text(l10n.updateOpenError)),
      ],
    );
  }
}

class ManualUpdateCheck extends ConsumerStatefulWidget {
  const ManualUpdateCheck({super.key});

  @override
  ConsumerState<ManualUpdateCheck> createState() => _ManualUpdateCheckState();
}

class _ManualUpdateCheckState extends ConsumerState<ManualUpdateCheck> {
  UpdateStatus? _status;
  bool _busy = false;

  Future<void> _check() async {
    setState(() {
      _busy = true;
      _status = null;
    });
    final status = await ref
        .read(updateNoticeProvider.notifier)
        .checkManually();
    if (!mounted) return;
    setState(() {
      _status = status;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        OutlinedButton.icon(
          key: const Key('check_for_updates'),
          onPressed: _busy ? null : _check,
          icon: _busy
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.refresh_rounded),
          label: Text(
            _busy ? l10n.updateChecking : l10n.updateCheck,
            textAlign: TextAlign.center,
          ),
        ),
        if (_status == UpdateStatus.available)
          StoreUpdateNotice(onOpened: () => setState(() => _status = null))
        else if (_status != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _status == UpdateStatus.current
                    ? l10n.updateCurrent
                    : l10n.updateUnavailable,
              ),
            ),
          ),
      ],
    );
  }
}
