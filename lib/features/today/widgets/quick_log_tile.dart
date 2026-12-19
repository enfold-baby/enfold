import 'package:flutter/material.dart';

import '../../../core/theme/app_colors.dart';
import '../../../l10n/generated/app_localizations.dart';
import '../../../widgets/bloom_surface.dart';
import '../models/log_type.dart';

class QuickLogTile extends StatelessWidget {
  const QuickLogTile({
    super.key,
    required this.type,
    required this.color,
    required this.onTap,
    this.onLongPress,
    this.supportingText,
    this.detailText,
    this.trailing,
  });

  final LogType type;
  final Color color;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? supportingText;
  final String? detailText;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppL10n.of(context);
    final label = type.label(l10n);
    final supporting = supportingText ?? l10n.quickLogSupporting;
    final brightness = theme.brightness;
    final isDark = brightness == Brightness.dark;
    final captionStyle = theme.textTheme.labelMedium?.copyWith(
      color: AppColors.mutedText(brightness),
      fontWeight: FontWeight.w700,
    );

    return BloomSurface(
      onTap: onTap,
      onLongPress: onLongPress,
      semanticLabel: [label, supporting, ?detailText].join('. '),
      padding: EdgeInsets.symmetric(
        horizontal: MediaQuery.sizeOf(context).width < 360 ? 12 : 16,
        vertical: 16,
      ),
      radius: 22,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 112),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: isDark
                        ? color.withValues(alpha: 0.2)
                        : _softColor(type),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Icon(
                    type.icon,
                    color: AppColors.readableInk(color, brightness),
                    size: 24,
                  ),
                ),
                const Spacer(),
                trailing ??
                    Icon(
                      Icons.arrow_outward_rounded,
                      size: 18,
                      color: AppColors.mutedText(brightness),
                    ),
              ],
            ),
            const SizedBox(height: 8),
            Text(label, style: theme.textTheme.titleMedium),
            const SizedBox(height: 2),
            if (supportingText == null)
              Text(
                supporting,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppColors.mutedText(brightness),
                  fontWeight: FontWeight.w700,
                ),
              )
            else ...[
              Text(
                supporting,
                style: captionStyle?.copyWith(fontWeight: FontWeight.w800),
              ),
              if (detailText case final detail?)
                Text(detail, style: captionStyle),
            ],
          ],
        ),
      ),
    );
  }

  Color _softColor(LogType type) => switch (type) {
    LogType.feed => AppColors.sageMist,
    LogType.diaper => AppColors.bloomMist,
    LogType.sleep => AppColors.sleepMist,
    LogType.medication => AppColors.amberMist,
    LogType.pumping => AppColors.pumpLavender.withValues(alpha: 0.14),
    LogType.solids => AppColors.orchard.withValues(alpha: 0.14),
    LogType.tummyTime => AppColors.tummyCoral.withValues(alpha: 0.14),
  };
}
