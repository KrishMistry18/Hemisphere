import 'dart:math';
import 'package:flutter/material.dart';

import '../../services/emissions_calculator.dart';
import '../../theme/app_theme.dart';

class EmissionResultScreen extends StatefulWidget {
  final EmissionEstimateSummary summary;
  final String vehicleLabel;
  final bool isDemoSimulation;

  const EmissionResultScreen({
    super.key,
    required this.summary,
    required this.vehicleLabel,
    this.isDemoSimulation = false,
  });

  @override
  State<EmissionResultScreen> createState() => _EmissionResultScreenState();
}

class _EmissionResultScreenState extends State<EmissionResultScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  double get _kg => widget.summary.ageAdjustedKg;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );

    double targetValue = 0.0;
    if (_kg <= 10.0) {
      targetValue = (_kg / 10.0) * 0.333;
    } else if (_kg <= 30.0) {
      targetValue = 0.333 + ((_kg - 10.0) / 20.0) * 0.333;
    } else {
      final maxRed = max(90.0, _kg * 1.5);
      targetValue = 0.666 + ((_kg - 30.0) / (maxRed - 30.0)) * 0.334;
    }
    targetValue = targetValue.clamp(0.0, 1.0);

    _animation = Tween<double>(
      begin: 0.0,
      end: targetValue,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic));

    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Color get _categoryColor {
    if (_kg <= 10.0) return AppColors.green;
    if (_kg <= 30.0) return AppColors.yellow;
    return AppColors.red;
  }

  String get _categoryLabel {
    if (_kg <= 10.0) return 'LOW';
    if (_kg <= 30.0) return 'MODERATE';
    return 'HIGH';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.summary;
    final catColor = _categoryColor;

    return Scaffold(
      backgroundColor: context.h.background,
      appBar: AppBar(
        title: const Text('Emission Estimate'),
        backgroundColor: Colors.transparent,
        elevation: 0,
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                if (widget.isDemoSimulation)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 16),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.yellow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.black, width: 2),
                    ),
                    child: Text(
                      'DEMO PREVIEW: This estimate was NOT persisted to Firestore.',
                      style: AppTextStyles.labelLarge
                          .copyWith(color: AppColors.black, fontSize: 12),
                      textAlign: TextAlign.center,
                    ),
                  ),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
                  decoration: BoxDecoration(
                    color: context.h.card,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.black, width: 2),
                    boxShadow: const [
                      BoxShadow(
                        color: AppColors.black,
                        blurRadius: 0,
                        offset: Offset(4, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 180,
                        width: double.infinity,
                        child: AnimatedBuilder(
                          animation: _animation,
                          builder: (_, __) => CustomPaint(
                            painter: MeterPainter(_animation.value),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '${_kg.toStringAsFixed(2)} kg CO₂',
                        style: AppTextStyles.displayMedium
                            .copyWith(color: catColor),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${widget.vehicleLabel} • ${s.distanceKm.toStringAsFixed(1)} km',
                        style: AppTextStyles.bodySmall
                            .copyWith(color: context.h.textSecondary),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: catColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: catColor),
                        ),
                        child: Text(
                          _categoryLabel,
                          style: AppTextStyles.labelMedium.copyWith(
                            color: catColor,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          _buildMetric('Base Estimate',
                              '${s.primaryKg.toStringAsFixed(2)} kg'),
                          Container(
                            height: 36,
                            width: 1,
                            color: context.h.divider,
                          ),
                          _buildMetric(
                            'Age-Adjusted (×${s.ageFactor.toStringAsFixed(2)})',
                            '${s.ageAdjustedKg.toStringAsFixed(2)} kg',
                          ),
                          Container(
                            height: 36,
                            width: 1,
                            color: context.h.divider,
                          ),
                          _buildMetric(
                            'Factor',
                            '${s.co2GramsPerKm.toStringAsFixed(0)} g/km',
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: context.h.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Method: ${s.methodLabel}',
                              style: AppTextStyles.labelMedium.copyWith(
                                color: context.h.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.assumptionNote,
                              style: AppTextStyles.caption.copyWith(
                                color: context.h.textSecondary,
                                height: 1.4,
                              ),
                            ),
                            if (s.secondaryModelKg != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                'Secondary artifact comparison: ${s.secondaryModelKg!.toStringAsFixed(2)} kg '
                                '(${s.secondaryModelWarning ?? "not averaged into primary result"})',
                                style: AppTextStyles.caption.copyWith(
                                  color: AppColors.red,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    onPressed: () => Navigator.pop(context, true),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.green,
                      foregroundColor: AppColors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.black, width: 2),
                      ),
                    ),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetric(String label, String value) {
    return Expanded(
      child: Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: AppTextStyles.caption.copyWith(
              color: context.h.textSecondary,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            value,
            textAlign: TextAlign.center,
            style: AppTextStyles.labelLarge.copyWith(
              color: context.h.textPrimary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class MeterPainter extends CustomPainter {
  final double percentage;

  MeterPainter(this.percentage);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height - 10);
    final radius = min(size.width / 2, size.height) - 20;

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 18
      ..strokeCap = StrokeCap.round;

    final rect = Rect.fromCircle(center: center, radius: radius);

    paint.color = AppColors.green;
    canvas.drawArc(rect, pi, pi / 3, false, paint);
    paint.color = AppColors.yellow;
    canvas.drawArc(rect, pi + pi / 3, pi / 3, false, paint);
    paint.color = AppColors.red;
    canvas.drawArc(rect, pi + 2 * pi / 3, pi / 3, false, paint);

    final angle = pi + (percentage * pi);
    final end = Offset(
      center.dx + (radius + 6) * cos(angle),
      center.dy + (radius + 6) * sin(angle),
    );

    canvas.drawLine(
      center,
      end,
      Paint()
        ..color = AppColors.yellow
        ..strokeWidth = 7
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawLine(
      center,
      end,
      Paint()
        ..color = AppColors.black
        ..strokeWidth = 3.5
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(center, 12, Paint()..color = AppColors.yellow);
    canvas.drawCircle(center, 8, Paint()..color = AppColors.black);
  }

  @override
  bool shouldRepaint(covariant MeterPainter oldDelegate) =>
      oldDelegate.percentage != percentage;
}
