import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';

/// Long ingredient names and observations need to wrap, including at 200% text.
class MealChoice extends StatelessWidget {
  const MealChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: () => onSelected(!selected),
        style: OutlinedButton.styleFrom(
          backgroundColor: selected ? AppColors.orchard : null,
          foregroundColor: selected
              ? Colors.white
              : theme.colorScheme.onSurface,
          side: selected ? const BorderSide(color: AppColors.orchard) : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          textStyle: theme.textTheme.labelLarge,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const Icon(Icons.check, size: 18),
              const SizedBox(width: 6),
            ],
            Flexible(child: Text(label)),
          ],
        ),
      ),
    );
  }
}
