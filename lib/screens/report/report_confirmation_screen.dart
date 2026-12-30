import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'report_form_screen.dart';

class ReportConfirmationScreen extends StatelessWidget {
  final ReportType reportType;
  final double latitude;
  final double longitude;
  final ReportLocationSource locationSource;
  final String detectedClass;
  final String classificationMode;
  final String reportId;
  final bool isDemoSimulation;

  const ReportConfirmationScreen({
    super.key,
    required this.reportType,
    required this.latitude,
    required this.longitude,
    required this.locationSource,
    required this.detectedClass,
    required this.classificationMode,
    required this.reportId,
    this.isDemoSimulation = false,
  });

  @override
  Widget build(BuildContext context) {
    final locationLabel = locationSource == ReportLocationSource.gps
        ? 'GPS-confirmed'
        : 'Manually selected';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  const SizedBox(height: 24),
                  Container(
                    width: 96,
                    height: 96,
                    decoration: BoxDecoration(
                      color: (isDemoSimulation ? AppColors.yellow : AppColors.green)
                          .withValues(alpha: 0.18),
                      shape: BoxShape.circle,
                      border: Border.all(color: AppColors.black, width: 2),
                    ),
                    child: Icon(
                      isDemoSimulation
                          ? Icons.science_rounded
                          : Icons.check_circle_rounded,
                      color: isDemoSimulation ? AppColors.black : AppColors.green,
                      size: 54,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    isDemoSimulation
                        ? 'Demo Report Simulated'
                        : 'Community Report Saved',
                    style: AppTextStyles.displayMedium
                        .copyWith(color: context.h.textPrimary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    isDemoSimulation
                        ? 'No Firestore document was created and no real users were notified.'
                        : 'What Hemisphere actually recorded:',
                    style: AppTextStyles.bodyMedium
                        .copyWith(color: context.h.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  _InfoRowCard(
                    icon: Icons.location_on_rounded,
                    title: 'Community Map Marker',
                    subtitle: isDemoSimulation
                        ? 'Simulated pin only (not persisted)'
                        : 'Saved atomically to Firestore map_markers',
                    color: AppColors.yellow,
                  ),
                  const SizedBox(height: 10),
                  _InfoRowCard(
                    icon: Icons.feed_rounded,
                    title: 'Community Feed Post',
                    subtitle: isDemoSimulation
                        ? 'Simulated post only (not persisted)'
                        : 'Published under your account name (not as an official alert)',
                    color: AppColors.green,
                  ),
                  const SizedBox(height: 10),
                  _InfoRowCard(
                    icon: Icons.category_rounded,
                    title: 'Category: ${detectedClass[0].toUpperCase()}${detectedClass.substring(1)}',
                    subtitle: classificationMode,
                    color: const Color(0xFF2196F3),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AppColors.red.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.red, width: 1.5),
                    ),
                    child: Text(
                      'Important: Hospitals, police, ambulances, and municipal authorities are NOT automatically notified by Hemisphere. For urgent emergencies, contact local emergency services directly.',
                      style: AppTextStyles.caption.copyWith(
                        color: context.h.textPrimary,
                        height: 1.4,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: context.h.card,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.black, width: 1.5),
                    ),
                    child: Column(
                      children: [
                        Text(
                          '${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)} ($locationLabel)',
                          style: AppTextStyles.bodySmall
                              .copyWith(color: context.h.textPrimary),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Reference ID: $reportId',
                          style: AppTextStyles.caption
                              .copyWith(color: context.h.textCaption),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 54,
                    child: ElevatedButton(
                      onPressed: () {
                        Navigator.of(context).popUntil((route) => route.isFirst);
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.yellow,
                        foregroundColor: AppColors.black,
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
      ),
    );
  }
}

class _InfoRowCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  const _InfoRowCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: context.h.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.black, width: 1.5),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: AppColors.black, size: 22),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTextStyles.labelLarge
                      .copyWith(fontSize: 13, color: context.h.textPrimary),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: AppTextStyles.caption
                      .copyWith(color: context.h.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
