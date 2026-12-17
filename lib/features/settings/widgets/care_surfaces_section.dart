import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/generated/app_localizations.dart';
import '../../../services/care_surfaces/care_surfaces.dart';

class CareSurfacesSection extends ConsumerWidget {
  const CareSurfacesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppL10n.of(context);
    final enabled = ref.watch(externalTimersProvider);
    final access = ref.watch(timerAccessProvider).valueOrNull;
    final unsupported = Platform.isIOS && access == TimerAccess.unsupported;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('lock_screen_timers'),
          title: Text(l10n.careTimersTitle),
          subtitle: Text(
            unsupported ? l10n.careTimersOlderIOS : l10n.careTimersInfo,
          ),
          value: enabled.valueOrNull == true,
          onChanged: unsupported || enabled.isLoading
              ? null
              : (value) async {
                  try {
                    await ref
                        .read(externalTimersProvider.notifier)
                        .setEnabled(value);
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(l10n.nursingError)),
                      );
                    }
                  }
                },
        ),
        if (enabled.valueOrNull == true && access == TimerAccess.blocked)
          ListTile(
            title: Text(l10n.careTimersSettings),
            subtitle: Text(
              Platform.isIOS
                  ? l10n.careTimersBlockedIOS
                  : l10n.careTimersBlockedAndroid,
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => careChannel.invokeMethod<void>('settings'),
          ),
        ListTile(
          title: Text(l10n.careWidgetTitle),
          subtitle: Text(l10n.careWidgetInfo),
          trailing: const Icon(Icons.widgets_outlined),
        ),
      ],
    );
  }
}
