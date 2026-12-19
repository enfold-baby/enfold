import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../services/api/api_exception.dart';
import '../../services/api/enfold_api_client.dart';
import '../../services/auth/auth_providers.dart';
import '../../widgets/bloom_surface.dart';

class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});

  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

enum _Failure { email, limit, delivery }

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  final _form = GlobalKey<FormState>();
  final _message = TextEditingController();
  final _email = TextEditingController();
  final _emailFocus = FocusNode();
  FeedbackCategory _category = FeedbackCategory.idea;
  bool _sending = false;
  _Failure? _failure;

  @override
  void dispose() {
    _message.dispose();
    _email.dispose();
    _emailFocus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_sending) return;
    final errors = _form.currentState!.validateGranularly();
    if (errors.isNotEmpty) {
      // The first field can be well above the send button at large text sizes.
      final field = errors.first;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (field.mounted) {
          Scrollable.ensureVisible(field.context, alignment: .5);
        }
      });
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _sending = true;
      _failure = null;
    });
    try {
      await ref
          .read(apiClientProvider)
          .sendFeedback(
            category: _category,
            message: _message.text,
            replyEmail: _email.text,
          );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _failure = switch (error) {
          ApiException(statusCode: 429) => _Failure.limit,
          ApiException(statusCode: 422) when _email.text.trim().isNotEmpty =>
            _Failure.email,
          _ => _Failure.delivery,
        };
      });
      if (_failure == _Failure.email) _emailFocus.requestFocus();
      return;
    }
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    final messenger = ScaffoldMessenger.of(context);
    final sent = AppL10n.of(context).feedbackSent;
    Navigator.of(context).pop();
    messenger.showSnackBar(SnackBar(content: Text(sent)));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppL10n.of(context);
    final theme = Theme.of(context);
    final issue = _category == FeedbackCategory.problem;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 8,
        toolbarHeight: MediaQuery.textScalerOf(context).scale(16) > 20
            ? 80
            : kToolbarHeight,
        title: Text(l.feedbackTitle, maxLines: 2, softWrap: true),
      ),
      body: SafeArea(
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l.feedbackTopic, style: theme.textTheme.titleLarge),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final category in FeedbackCategory.values)
                      ChoiceChip(
                        key: Key('feedback_${category.name}'),
                        label: Text(switch (category) {
                          FeedbackCategory.idea => l.feedbackIdea,
                          FeedbackCategory.problem => l.feedbackProblem,
                          FeedbackCategory.other => l.feedbackOther,
                        }),
                        selected: _category == category,
                        onSelected: _sending
                            ? null
                            : (_) => setState(() => _category = category),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                TextFormField(
                  key: const Key('feedback_message'),
                  controller: _message,
                  enabled: !_sending,
                  minLines: 4,
                  maxLines: 8,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    floatingLabelBehavior: FloatingLabelBehavior.always,
                    alignLabelWithHint: true,
                    labelText: l.feedbackMessage,
                    hintText: issue ? l.feedbackProblemHint : l.feedbackHint,
                    hintMaxLines: 6,
                    errorMaxLines: 4,
                  ),
                  validator: (value) {
                    final text = value?.trim() ?? '';
                    if (text.isEmpty) return l.feedbackRequired;
                    if (text.runes.length > 2000) return l.feedbackTooLong;
                    return null;
                  },
                ),
                const SizedBox(height: 8),
                Text(l.feedbackEmail, style: theme.textTheme.titleMedium),
                const SizedBox(height: 6),
                Semantics(
                  label: l.feedbackEmail,
                  child: TextFormField(
                    key: const Key('feedback_email'),
                    focusNode: _emailFocus,
                    enabled: !_sending,
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.alternate_email),
                      errorMaxLines: 4,
                      errorText: _failure == _Failure.email
                          ? l.settingsAccountInvalidEmail
                          : null,
                    ),
                    onChanged: (_) {
                      if (_failure == _Failure.email) {
                        setState(() => _failure = null);
                      }
                    },
                    validator: (value) {
                      final email = value?.trim() ?? '';
                      if (email.isEmpty) return null;
                      if (email.length > 254 ||
                          !RegExp(
                            r'^[^<>\s@]+@[^<>\s@]+\.[^<>\s@]+$',
                          ).hasMatch(email)) {
                        return l.settingsAccountInvalidEmail;
                      }
                      return null;
                    },
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.lock_outline_rounded, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l.feedbackPrivacy,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppColors.mutedText(theme.brightness),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                if (_failure == _Failure.limit ||
                    _failure == _Failure.delivery) ...[
                  BloomSurface(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            _failure == _Failure.limit
                                ? l.feedbackLimit
                                : l.feedbackFailed,
                          ),
                        ),
                        const SizedBox(height: 6),
                        const SelectableText('support@enfold.baby'),
                        TextButton.icon(
                          key: const Key('feedback_copy'),
                          icon: const Icon(Icons.copy_rounded),
                          onPressed: () async {
                            await Clipboard.setData(
                              ClipboardData(text: _message.text),
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(l.feedbackCopied)),
                              );
                            }
                          },
                          label: Text(l.feedbackCopy),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                ],
                FilledButton(
                  key: const Key('feedback_send'),
                  onPressed: _sending ? null : _send,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: Text(
                    _sending ? l.feedbackSending : l.feedbackSend,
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
