import 'package:enfold/features/logs/logs_hub_screen.dart';
import 'package:enfold/features/logs/models/log_period_filter.dart';
import 'package:enfold/features/logs/providers/logs_providers.dart';
import 'package:enfold/features/logs/widgets/trend_chart.dart';
import 'package:enfold/features/today/models/care_log_details.dart';
import 'package:enfold/features/today/models/log_type.dart';
import 'package:enfold/features/today/models/nursing_session.dart';
import 'package:enfold/services/database/database_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/localized_app.dart';
import '../helpers/test_database.dart';

void main() {
  late ProviderContainer container;
  late String baby;
  final now = DateTime.now();
  Future<void> prepare() async {
    container = createTestContainer();
    baby = await container
        .read(databaseProvider)
        .careLogDao
        .ensureDefaultBaby();
    addTearDown(container.dispose);
  }

  Future<String> save(LogType type, CareLogDetails details, {int daysAgo = 0}) {
    return container
        .read(databaseProvider)
        .careLogDao
        .insertLog(
          babyId: baby,
          type: type.apiType,
          occurredAt: daysAgo == 0
              ? now
              : DateTime(now.year, now.month, now.day - daysAgo, 12),
          detailsJson: details.toJsonString(),
        );
  }

  Future<void> open(
    WidgetTester tester, {
    bool ro = false,
    bool small = false,
  }) async {
    tester.view.physicalSize = Size(small ? 320 : 390, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: localizedApp(
          MediaQuery(
            data: MediaQueryData(
              size: tester.view.physicalSize,
              textScaler: TextScaler.linear(small ? 1.4 : 1),
            ),
            child: const LogsHubScreen(),
          ),
          locale: Locale(ro ? 'ro' : 'en'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(ro ? 'Tendințe' : 'Trends'));
    await tester.pumpAndSettle();
  }

  String value(WidgetTester tester, String key) =>
      tester.widget<Text>(find.byKey(Key(key))).data!;

  testWidgets(
    'bar selection, row selection and ranges respect missing days and isolate list filters',
    (tester) async {
      await prepare();
      const bottle = CareLogDetails(feedMode: 'formula', bottleMl: 90);
      await save(LogType.feed, bottle);
      await save(LogType.feed, bottle, daysAgo: 2);
      await save(LogType.feed, bottle, daysAgo: 2);
      await save(LogType.feed, bottle, daysAgo: 14);
      container.read(hubLogTypeFilterProvider.notifier).state = {
        LogType.diaper,
      };
      await open(tester);
      expect(value(tester, 'total_feeds'), '3');
      expect(value(tester, 'trend_average'), '1.5');
      await tester.tap(find.byKey(const Key('trend_day_4')));
      await tester.pumpAndSettle();
      expect(value(tester, 'day_bottle'), '180 ml');
      await tester.tap(find.byKey(const Key('metric_bottle')));
      await tester.pumpAndSettle();
      expect(value(tester, 'trend_average'), '135 ml');
      await tester.tap(find.byTooltip('Next day'));
      await tester.pumpAndSettle();
      expect(value(tester, 'day_bottle'), '—');
      await tester.tap(find.text('30 days'));
      await tester.pumpAndSettle();
      expect(value(tester, 'total_bottle'), '360 ml');
      expect(value(tester, 'day_bottle'), '—');
      expect(find.byKey(const Key('trend_day_29')), findsOneWidget);
      await tester.tap(find.text('List'));
      await tester.pumpAndSettle();
      expect(container.read(hubLogTypeFilterProvider), {LogType.diaper});
      expect(
        container.read(hubLogPeriodProvider).preset,
        LogPeriodPreset.last7Days,
      );
    },
  );

  testWidgets(
    'a Romanian narrow screen supports all categories and localized fluid ounces',
    (tester) async {
      await prepare();
      await container
          .read(databaseProvider)
          .settingsDao
          .setUseImperialUnits(true);
      await save(
        LogType.feed,
        const CareLogDetails(feedMode: 'formula', bottleMl: 75),
      );
      await save(LogType.diaper, const CareLogDetails(wet: true, dirty: true));
      await save(LogType.pumping, const CareLogDetails(bottleMl: 75));
      await save(
        LogType.tummyTime,
        const CareLogDetails(
          activity: CareLogDetails.tummyTimeActivity,
          durationMinutes: 9,
        ),
      );
      await save(
        LogType.sleep,
        const CareLogDetails(durationMinutes: 120),
        daysAgo: 1,
      );
      await open(tester, ro: true, small: true);
      expect(find.text('Somn total'), findsWidgets);
      await tester.tap(find.text('30 de zile'));
      await tester.pumpAndSettle();
      for (final item in ['feed', 'diaper', 'tummyTime', 'pumping']) {
        await tester.tap(find.byKey(Key('trends_$item')));
        await tester.pumpAndSettle();
        expect(find.byType(TrendChart), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
      expect(value(tester, 'total_milk'), '2,5 fl oz');
      expect(find.text('Media zilnică'), findsOneWidget);
    },
  );

  testWidgets(
    'live feeds stay out, local edits and deletes update the chart offline',
    (tester) async {
      await prepare();
      await save(
        LogType.feed,
        CareLogDetails.fromNursing(NursingSession.start(NursingSide.left, now)),
      );
      await open(tester);
      await container
          .read(databaseProvider)
          .careLogDao
          .insertLog(
            babyId: baby,
            type: 'note',
            occurredAt: now,
            note: 'Not tummy time',
          );
      await tester.pumpAndSettle();
      expect(find.text('No entries in this period'), findsOneWidget);
      final id = await save(
        LogType.feed,
        const CareLogDetails(feedMode: 'formula', bottleMl: 120),
      );
      await tester.pumpAndSettle();
      expect(value(tester, 'day_bottle'), '120 ml');
      final dao = container.read(databaseProvider).careLogDao;
      await dao.updateLog(
        logId: id,
        detailsJson: const CareLogDetails(
          feedMode: 'formula',
          bottleMl: 80,
        ).toJsonString(),
      );
      await tester.pumpAndSettle();
      expect(value(tester, 'day_bottle'), '80 ml');
      await dao.softDeleteLog(id);
      await tester.pumpAndSettle();
      expect(find.byType(TrendChart), findsNothing);
    },
  );
}
