import 'package:flutter/material.dart';

import 'app_colors.dart';

typedef MacroValues = ({
  String amount,
  ({String goal, String left, double fraction})? progress,
});

class MacroGrid extends StatelessWidget {
  final MacroValues protein;
  final MacroValues carbs;
  final MacroValues fats;

  const MacroGrid({
    super.key,
    required this.protein,
    required this.carbs,
    required this.fats,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(child: _MacroCard('Protein', AppColors.protein, protein)),
        const SizedBox(width: 10),
        Expanded(child: _MacroCard('Carbs', AppColors.carbs, carbs)),
        const SizedBox(width: 10),
        Expanded(child: _MacroCard('Fats', AppColors.fats, fats)),
      ],
    );
  }
}

class _MacroCard extends StatelessWidget {
  final String title;
  final Color color;
  final MacroValues values;

  const _MacroCard(this.title, this.color, this.values);

  @override
  Widget build(BuildContext context) {
    final progress = values.progress;
    const labelStyle = TextStyle(fontSize: 12, color: AppColors.mutedText);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.divider),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: labelStyle),
          const SizedBox(height: 4),
          SizedBox(
            width: double.infinity,
            height: 38,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                values.amount,
                maxLines: 1,
                softWrap: false,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ),
          if (progress != null) ...[
            Text(progress.goal, style: labelStyle),
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: progress.fraction,
              minHeight: 6,
              borderRadius: BorderRadius.circular(999),
              backgroundColor: AppColors.divider,
              color: color,
            ),
            const SizedBox(height: 8),
            Text(progress.left, style: labelStyle),
          ],
        ],
      ),
    );
  }
}
