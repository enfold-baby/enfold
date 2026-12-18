import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../widgets/segment_label.dart';
import '../../today/models/log_type.dart';
import '../models/daily_timeline.dart';

/// Each lane is one accessible target. The list below gives every mark its
/// own time, details and actions, including entries at the same instant.
class TimelineChart extends StatelessWidget {
  const TimelineChart({
    super.key,
    required this.timeline,
    required this.now,
    required this.use24Hour,
    required this.selected,
    required this.onSelect,
  });

  final DailyTimeline timeline;
  final DateTime now;
  final bool use24Hour;
  final LogType? selected;
  final ValueChanged<LogType?> onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = AppL10n.of(context);
    final brightness = Theme.of(context).brightness;
    final muted = AppColors.mutedText(brightness);
    final day = timeline.day;
    final ticks = [
      for (var h = 0; h <= 24; h += 6)
        DateTime(day.year, day.month, day.day, h),
    ];
    final positions = ticks.map(timeline.position).toList();
    final live = !now.isBefore(day) && now.isBefore(timeline.until);
    final lanes = <LogType, List<TimelineItem>>{};
    for (final item in timeline.items) {
      (lanes[item.entry.type] ??= []).add(item);
    }
    const labelWidth = 76.0;
    const inset = 12.0;
    final axis = DateFormat(use24Hour ? 'HH' : 'ha', l10n.localeName);

    return Column(
      children: [
        ExcludeSemantics(
          child: Padding(
            padding: const EdgeInsets.only(
              left: labelWidth + inset,
              right: inset,
            ),
            child: LayoutBuilder(
              builder: (context, box) {
                final width = math.min(40.0, box.maxWidth / 5);
                return SizedBox(
                  height: 22,
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      for (var i = 0; i < ticks.length; i++)
                        Positioned(
                          left: positions[i] * box.maxWidth - width / 2,
                          width: width,
                          height: 20,
                          child: DefaultTextStyle(
                            style: Theme.of(
                              context,
                            ).textTheme.labelMedium!.copyWith(color: muted),
                            child: SegmentLabel(
                              use24Hour && i == 4
                                  ? '24'
                                  : axis.format(ticks[i]),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
        for (final type in [
          LogType.sleep,
          ...LogType.values.where((t) => t != LogType.sleep),
        ])
          if (lanes[type] case final items?)
            Semantics(
              button: true,
              selected: selected == type,
              label: '${type.label(l10n)}, ${l10n.timelineCount(items.length)}',
              child: InkWell(
                key: Key('timeline_lane_${type.formSegment}'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => onSelect(selected == type ? null : type),
                child: ExcludeSemantics(
                  child: Ink(
                    height: 52,
                    decoration: BoxDecoration(
                      color: selected == type
                          ? type.color.withValues(alpha: .16)
                          : null,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: labelWidth,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                type.icon,
                                size: 20,
                                color: AppColors.readableInk(
                                  type.color,
                                  brightness,
                                ),
                              ),
                              const SizedBox(height: 1),
                              SizedBox(
                                height: 19,
                                child: DefaultTextStyle(
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium!
                                      .copyWith(
                                        color: muted,
                                        fontWeight: FontWeight.w800,
                                      ),
                                  child: SegmentLabel(type.label(l10n)),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: inset,
                            ),
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _LanePainter(
                                ticks: positions,
                                cursor: live ? timeline.position(now) : null,
                                marks: [
                                  for (final item in items)
                                    (
                                      timeline.position(item.start),
                                      item.end == null
                                          ? null
                                          : timeline.position(item.end!),
                                    ),
                                ],
                                color: AppColors.readableInk(
                                  type.color,
                                  brightness,
                                ),
                                rule: muted.withValues(alpha: .16),
                                cursorColor: AppColors.readableInk(
                                  AppColors.bloomDeep,
                                  brightness,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
      ],
    );
  }
}

class _LanePainter extends CustomPainter {
  const _LanePainter({
    required this.ticks,
    required this.cursor,
    required this.marks,
    required this.color,
    required this.rule,
    required this.cursorColor,
  });

  final List<double> ticks;
  final double? cursor;
  final List<(double, double?)> marks;
  final Color color;
  final Color rule;
  final Color cursorColor;

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.height / 2;
    final pen = Paint()..color = rule;
    for (final tick in ticks) {
      final x = tick * size.width;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), pen);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, middle - 7, size.width, 14),
        const Radius.circular(7),
      ),
      pen..color = color.withValues(alpha: .12),
    );
    if (cursor case final position?) {
      final x = position * size.width;
      canvas.drawLine(
        Offset(x, 0),
        Offset(x, size.height),
        pen
          ..color = cursorColor
          ..strokeWidth = 1.5,
      );
    }

    // Stack only marks that touch. A busy morning shouldn't move or shrink
    // isolated entries later in the day.
    pen.color = color;
    var first = 0;
    while (first < marks.length) {
      final ends = <double>[];
      final rows = <int>[];
      var right = double.negativeInfinity;
      for (var i = first; i < marks.length; i++) {
        final (start, end) = marks[i];
        final left = start * size.width - (end == null ? 5 : 0);
        if (left > right + 2 && i > first) break;
        var row = ends.indexWhere((last) => last + 2 < left);
        if (row == -1) {
          row = ends.length;
          ends.add(0);
        }
        ends[row] = end == null
            ? left + 10
            : math.max(left + 3, end * size.width);
        right = math.max(right, ends[row]);
        rows.add(row);
      }
      final height = math.min(14.0, (size.height - 8) / ends.length);
      for (final row in rows) {
        final (start, end) = marks[first++];
        final x = start * size.width;
        final y = middle + (row - (ends.length - 1) / 2) * height;
        if (end == null) {
          canvas.drawCircle(Offset(x, y), math.min(5, height * .44), pen);
        } else {
          final width = math.max(3.0, (end - start) * size.width);
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromLTWH(
                math.min(x, size.width - width),
                y - height * .43,
                width,
                height * .86,
              ),
              const Radius.circular(6),
            ),
            pen,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(_LanePainter oldDelegate) => true;
}
