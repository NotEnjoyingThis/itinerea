// SPDX-License-Identifier: GPL-3.0-or-later

import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../theme/app_theme.dart';

/// An honesty label (T4): a small chip with a dashed border and secondary
/// text, with the same look everywhere in the app: "Estimate", "Entered by
/// hand", "Saved on 12/03" (docs/DESIGN.md, section 6).
class HonestyLabel extends StatelessWidget {
  /// Creates the label [text].
  const HonestyLabel(this.text, {super.key});

  /// What the label says.
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return CustomPaint(
      painter: _DashedBorder(theme.colorScheme.outline),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        child: Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final border = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          (Offset.zero & size).deflate(0.5),
          const Radius.circular(AppTheme.radiusSmall),
        ),
      );
    // Dashes of 3 px every 6 px along the border.
    for (final line in border.computeMetrics()) {
      for (var at = 0.0; at < line.length; at += 6) {
        canvas.drawPath(line.extractPath(at, min(at + 3, line.length)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}
