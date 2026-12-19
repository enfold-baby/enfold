import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../services/updates/review_controller.dart';
import '../../../services/updates/update_controller.dart';

class FeedbackSection extends ConsumerWidget {
  const FeedbackSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppL10n.of(context);
    final store = ref.watch(storeUpdatesProvider);
    final storeLabel = switch (store.platform) {
      TargetPlatform.iOS => l.reviewApple,
      TargetPlatform.android => l.reviewGoogle,
      _ => null,
    };
    final enabled = ref.watch(reviewPromptsProvider);
    final title = Theme.of(context).textTheme.titleMedium;
    return Column(
      children: [
        ListTile(
          key: const Key('settings_feedback'),
          leading: const Icon(Icons.chat_bubble_outline),
          title: Text(l.feedbackTitle, style: title),
          subtitle: Text(l.feedbackSubtitle),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push(AppRoutes.feedback),
        ),
        if (!kIsWeb && storeLabel != null) ...[
          ListTile(
            key: const Key('settings_rate'),
            leading: const Icon(Icons.star_outline_rounded),
            title: Text(l.reviewTitle, style: title),
            subtitle: Text(storeLabel),
            trailing: const Icon(Icons.open_in_new, size: 18),
            onTap: () async {
              final opened = await ref
                  .read(reviewPromptsProvider.notifier)
                  .openListing();
              if (!opened && context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(l.updateOpenError)));
              }
            },
          ),
          if (enabled.hasError)
            ListTile(
              title: Text(l.reviewPrompts, style: title),
              subtitle: Text(l.reviewPreferenceError),
              trailing: const Icon(Icons.refresh),
              onTap: () => ref.invalidate(reviewPromptsProvider),
            )
          else
            SwitchListTile.adaptive(
              key: const Key('settings_review_prompts'),
              title: Text(l.reviewPrompts, style: title),
              subtitle: Text(l.reviewPromptsHint),
              value: enabled.valueOrNull ?? false,
              onChanged: enabled.isLoading
                  ? null
                  : ref.read(reviewPromptsProvider.notifier).setEnabled,
            ),
        ],
      ],
    );
  }
}
