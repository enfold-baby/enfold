import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../models/care_trends.dart';

/// The entire column is a target, including days with no measurement.
/// The date controls below the chart also step through dense 30-day series.
class TrendChart extends StatelessWidget {
  const TrendChart({
    super.key,
    required this.days,
    required this.metric,
    required this.selected,
    required this.onSelect,
    required this.format,
  });

  final List<TrendDay> days;
  final TrendMetric metric;
  final int selected;
  final ValueChanged<int> onSelect;
  final String Function(num value) format;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    final ink = dark ? AppColors.nightAccent : AppColors.sageDeep;
    final bar = dark ? const Color(0xff659481) : const Color(0xff98b7a9);
    final rule = dark ? AppColors.nightLine : AppColors.sageMist;
    final peak = days.fold(1, (m, day) => math.max(m, day[metric] ?? 0));
    final compact = days.length > 7;
    final spoken = DateFormat.MMMMEEEEd(l10n.localeName);
    final axis = DateFormat.MMMd(l10n.localeName);
    final selectedDay = days[selected];
    final date = DateFormat.MMMEd(l10n.localeName).format(selectedDay.date);
    final amount = selectedDay[metric];

    return LayoutBuilder(
      builder: (context, constraints) {
        final column = constraints.maxWidth / days.length;
        void scrub(double position) {
          final index = (position / column).floor().clamp(0, days.length - 1);
          if (index != selected) onSelect(index);
        }

        Widget buildBar(int index) {
          final day = days[index];
          final value = day[metric];
          final active = selected == index;
          final label = value == null ? l10n.trendsMissing : format(value);
          return Expanded(
            child: Semantics(
              button: true,
              selected: active,
              label: '${spoken.format(day.date)}, $label',
              child: GestureDetector(
                key: ValueKey('trend_day_$index'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onSelect(index),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    if (!compact && value != null)
                      ExcludeSemantics(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
                          child: SizedBox(
                            height: 17,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                label,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: active
                                      ? ink
                                      : AppColors.mutedText(brightness),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    Container(
                      width: math.min(column * (compact ? .71 : .60), 38),
                      height: value == null || value == 0
                          ? 4
                          : math.max(6, (compact ? 112 : 100) * value / peak),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(compact ? 3 : 7),
                        color: value == null
                            ? rule
                            : active
                            ? ink
                            : bar,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }

        Widget tick(String label, {bool active = false}) {
          return FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              style: TextStyle(
                color: active ? ink : AppColors.mutedText(brightness),
                fontSize: 12,
                fontWeight: active ? FontWeight.w900 : FontWeight.w600,
              ),
            ),
          );
        }

        return Column(
          children: [
            GestureDetector(
              onHorizontalDragUpdate: (event) => scrub(event.localPosition.dx),
              child: SizedBox(
                height: 126,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (var i = 0; i < 4; i++)
                          Container(height: 1, color: rule),
                      ],
                    ),
                    Positioned(
                      left: column * selected,
                      width: column,
                      top: 0,
                      bottom: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ink.withValues(alpha: .09),
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                    ),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < days.length; i++) buildBar(i),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: compact
                  ? Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        for (final i in [0, days.length ~/ 2, days.length - 1])
                          Flexible(child: tick(axis.format(days[i].date))),
                      ],
                    )
                  : Row(
                      children: [
                        for (var i = 0; i < days.length; i++)
                          Expanded(
                            child: tick(
                              '${days[i].date.day}',
                              active: selected == i,
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                IconButton(
                  tooltip: l10n.trendsPrevious,
                  onPressed: selected == 0
                      ? null
                      : () => onSelect(selected - 1),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      compact || amount == null
                          ? '$date · ${amount == null ? l10n.trendsMissing : format(amount)}'
                          : date,
                      key: const Key('trend_selected_date'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w800, color: ink),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: l10n.trendsNext,
                  onPressed: selected == days.length - 1
                      ? null
                      : () => onSelect(selected + 1),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
