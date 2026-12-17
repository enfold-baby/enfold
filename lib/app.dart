import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/system_ui.dart';
import 'features/settings/providers/locale_providers.dart';
import 'features/settings/providers/theme_providers.dart';
import 'features/settings/providers/time_format_providers.dart';
import 'features/medication/providers/medication_routine_providers.dart';
import 'l10n/generated/app_localizations.dart';
import 'services/push/push_providers.dart';
import 'services/updates/update_controller.dart';
import 'services/reminders/care_reminder_providers.dart';

class EnfoldApp extends ConsumerWidget {
  const EnfoldApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(onboardedAtLaunchProvider);
    ref.watch(pushBootstrapProvider);
    ref.watch(careReminderBootstrapProvider);
    ref.watch(medicationRoutineBootstrapProvider);
    final themeMode =
        ref.watch(themeModeProvider).valueOrNull ?? ThemeMode.system;
    final use24Hour =
        ref.watch(use24HourTimeProvider).valueOrNull ?? false;
    final router = ref.watch(appRouterProvider);
    // Null follows the device language; anything we do not ship falls back to
    // English through `supportedLocales`.
    final locale = ref.watch(localeOverrideProvider).valueOrNull;

    return MaterialApp.router(
      title: 'Enfold',
      debugShowCheckedModeBanner: false,
      locale: locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: const [
        AppL10n.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) {
        // Month and weekday names come from intl, which reads a global. Keep it
        // on the locale Flutter actually resolved, so dates follow the UI.
        Intl.defaultLocale = Localizations.localeOf(context).toLanguageTag();
        return MediaQuery(
          data: MediaQuery.of(context).copyWith(
            alwaysUse24HourFormat: use24Hour,
          ),
          // Edge to edge: the bars stay transparent and their icons follow the
          // theme. Screens with an AppBar override this from deeper in the tree.
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUi.overlayStyle(Theme.of(context).brightness),
            child: child ?? const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = createAppRouter(ref);
  ref.onDispose(router.dispose);
  return router;
});