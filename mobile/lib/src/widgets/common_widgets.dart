import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/finance_models.dart';
import '../utils/formatters.dart';

class AppColors {
  static const Color primary = Color(0xFF236B49);
  static const Color primaryDark = Color(0xFF10251D);
  static const Color accent = Color(0xFF2F8F67);
  static const Color bg = Color(0xFFF5F7F5);
  static const Color cardBorder = Color(0xFFE7EDE8);
  static const Color muted = Color(0xFF75837A);
  static const Color danger = Color(0xFFB84F5C);
  static const Color amber = Color(0xFFAA721F);
  static const Color blue = Color(0xFF4560B4);

  static const List<Color> chartPalette = [
    Color(0xFF2F8F67),
    Color(0xFFE5A64B),
    Color(0xFF7B8FE8),
    Color(0xFFD77D83),
    Color(0xFF8854D0),
    Color(0xFF20BF6B),
    Color(0xFFFA8231),
    Color(0xFF4B6584),
  ];
}

void showAppMessage(BuildContext context, String msg, {bool isError = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).hideCurrentSnackBar();
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: isError ? AppColors.danger : AppColors.primary,
      behavior: SnackBarBehavior.floating,
    ),
  );
}

class SectionCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  const SectionCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor ?? AppColors.cardBorder),
      ),
      padding: padding,
      child: child,
    );
  }
}

class KpiTile extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;

  const KpiTile({
    super.key,
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: color.withAlpha(28),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(icon, size: 16, color: color),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: Color(0xFF183326),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(fontSize: 10, color: AppColors.muted),
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class StatusBadge extends StatelessWidget {
  final String text;
  final Color color;

  const StatusBadge({super.key, required this.text, required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(28),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: color),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  final IconData icon;
  final String message;

  const EmptyView({super.key, required this.icon, required this.message});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF0F5F1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, size: 28, color: AppColors.primary),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class CategoryDonutChart extends StatelessWidget {
  final List<CategoryBreakdown> items;
  const CategoryDonutChart({super.key, required this.items});

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const EmptyView(
        icon: Icons.pie_chart_outline,
        message: 'No expense breakdown data for this period.',
      );
    }
    return Row(
      children: [
        SizedBox(
          width: 120,
          height: 120,
          child: CustomPaint(painter: _DonutPainter(items)),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: items.take(6).toList().asMap().entries.map((entry) {
              final idx = entry.key;
              final item = entry.value;
              final color = AppColors.chartPalette[idx % AppColors.chartPalette.length];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        item.categoryName,
                        style: const TextStyle(fontSize: 11, color: Color(0xFF344C3C)),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      '${AppFormatters.money(item.totalAmount)} (${item.percentage.toStringAsFixed(0)}%)',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<CategoryBreakdown> items;
  _DonutPainter(this.items);

  @override
  void paint(Canvas canvas, Size size) {
    final total = items.fold<double>(0.0, (sum, e) => sum + e.totalAmount);
    if (total <= 0) return;

    final rect = Rect.fromLTWH(8, 8, size.width - 16, size.height - 16);
    var startAngle = -math.pi / 2;

    for (var i = 0; i < items.length; i++) {
      final sweep = (items[i].totalAmount / total) * 2 * math.pi;
      final paint = Paint()
        ..color = AppColors.chartPalette[i % AppColors.chartPalette.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = 22
        ..strokeCap = StrokeCap.butt;
      canvas.drawArc(rect, startAngle, sweep, false, paint);
      startAngle += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter oldDelegate) => oldDelegate.items != items;
}
