import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../providers/demo_mode_provider.dart';
import '../../theme/app_theme.dart';
import '../../widgets/tab_entry_animator.dart';
import 'report_form_screen.dart';
import 'sos_form_screen.dart';

class ReportScreen extends StatelessWidget {
  const ReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final isDemo = DemoModeProvider.instance.isDemoMode;

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned(
                                right: 0,
                                top: -12,
                                child: SizedBox(
                                  width: 140,
                                  height: 110,
                                  child: TabEntryAnimator(
                                    tabIndex: 2,
                                    delayMs: 50,
                                    child: SvgPicture.asset(
                                      'assets/images/report.svg',
                                      fit: BoxFit.contain,
                                      alignment: Alignment.topRight,
                                    ),
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.fromLTRB(0, 24, 148, 16),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    TabEntryAnimator(
                                      tabIndex: 2,
                                      child: Text(
                                        'Report',
                                        style: AppTextStyles.displayLarge
                                            .copyWith(color: context.h.textPrimary),
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    TabEntryAnimator(
                                      tabIndex: 2,
                                      delayMs: 40,
                                      child: Text(
                                        isDemo
                                            ? 'Preview community reporting (simulated — no real posts or alerts)'
                                            : 'Share community markers & feed updates',
                                        style: AppTextStyles.bodyMedium.copyWith(
                                          color: context.h.textSecondary,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: context.h.card,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.black, width: 2),
                          ),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                color: AppColors.red,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  'Community reports do NOT automatically contact police, hospitals, ambulances, or municipal authorities. For emergencies, call local emergency services directly.',
                                  style: AppTextStyles.caption.copyWith(
                                    color: context.h.textPrimary,
                                    height: 1.35,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 16),
                        _ReportActionCard(
                          title: 'Prepare SOS SMS',
                          subtitle:
                              'Opens your device SMS app with a drafted message and one-time GPS link. Does not guarantee transmission or live tracking.',
                          buttonLabel: isDemo ? 'PREVIEW SOS' : 'OPEN SOS COMPOSER',
                          icon: Icons.sos_rounded,
                          backgroundColor: AppColors.red,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const SosFormScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _ReportActionCard(
                          title: 'Report Accident / Construction',
                          subtitle:
                              'Creates a community incident marker and feed post for neighbors (does not dispatch emergency services).',
                          buttonLabel: isDemo ? 'PREVIEW REPORT' : 'CREATE REPORT',
                          icon: Icons.warning_rounded,
                          backgroundColor: const Color(0xFFFFA07A),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ReportFormScreen(
                                  reportType: ReportType.accident,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 16),
                        _ReportActionCard(
                          title: 'Report Waste',
                          subtitle:
                              'Logs overflowing bins or dumping as a community marker and feed post for local visibility.',
                          buttonLabel: isDemo ? 'PREVIEW REPORT' : 'CREATE REPORT',
                          icon: Icons.delete_sweep_rounded,
                          backgroundColor: AppColors.yellow,
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => const ReportFormScreen(
                                  reportType: ReportType.waste,
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: 110),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ReportActionCard extends StatelessWidget {
  final String title;
  final String subtitle;
  final String buttonLabel;
  final IconData icon;
  final Color backgroundColor;
  final VoidCallback onTap;

  const _ReportActionCard({
    required this.title,
    required this.subtitle,
    required this.buttonLabel,
    required this.icon,
    required this.backgroundColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: AppColors.black, width: 3),
          boxShadow: const [
            BoxShadow(
              color: AppColors.black,
              blurRadius: 0,
              offset: Offset(4, 4),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.black, width: 2),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.black,
                          blurRadius: 0,
                          offset: Offset(2, 2),
                        ),
                      ],
                    ),
                    child: Icon(icon, color: AppColors.black, size: 28),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      title,
                      style: AppTextStyles.displayMedium.copyWith(
                        color: AppColors.black,
                        fontSize: 22,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                subtitle,
                style: AppTextStyles.bodySmall.copyWith(
                  color: AppColors.black,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.black,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      buttonLabel,
                      style: AppTextStyles.caption.copyWith(
                        color: backgroundColor,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.2,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(
                      Icons.arrow_forward_rounded,
                      color: backgroundColor,
                      size: 16,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
