import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../models/feed_post.dart';
import '../../models/map_marker.dart';
import '../../providers/demo_mode_provider.dart';
import '../../providers/map_provider.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/ml_service.dart';
import '../../theme/app_theme.dart';
import 'report_confirmation_screen.dart';
import 'report_form_screen.dart';

class ReportProcessingScreen extends StatefulWidget {
  final ReportType reportType;
  final Uint8List? imageBytes;
  final String? imageName;
  final double latitude;
  final double longitude;
  final ReportLocationSource locationSource;
  final String description;

  const ReportProcessingScreen({
    super.key,
    required this.reportType,
    required this.imageBytes,
    this.imageName,
    required this.latitude,
    required this.longitude,
    required this.locationSource,
    required this.description,
  });

  @override
  State<ReportProcessingScreen> createState() => _ReportProcessingScreenState();
}

class _ReportProcessingScreenState extends State<ReportProcessingScreen> {
  final MLService _mlService = MLService();

  bool _analyzing = true;
  bool _isPersisting = false;
  ClassificationResult? _classification;
  String? _manualSelection;
  String? _persistError;

  bool get _isDemo => DemoModeProvider.instance.isDemoMode;

  List<String> get _manualCategories => widget.reportType == ReportType.accident
      ? ['accident', 'construction']
      : ['garbage'];

  @override
  void initState() {
    super.initState();
    _manualSelection = _manualCategories.first;
    _runAnalysis();
  }

  @override
  void dispose() {
    _mlService.dispose();
    super.dispose();
  }

  Future<void> _runAnalysis() async {
    if (widget.imageBytes == null) {
      setState(() {
        _analyzing = false;
        _classification = const ClassificationResult(
          status: MlStatus.modelUnavailable,
          message:
              'No photo provided for automated review. Confirm the category manually below.',
        );
      });
      return;
    }

    await _mlService.init();
    final result = widget.reportType == ReportType.accident
        ? await _mlService.predictSafety(widget.imageBytes!)
        : await _mlService.predictGarbage(widget.imageBytes!);

    if (!mounted) return;
    setState(() {
      _analyzing = false;
      _classification = result;
      if (result.isSuccess &&
          !result.isNormalOrClean &&
          _manualCategories.contains(result.label!.toLowerCase())) {
        _manualSelection = result.label!.toLowerCase();
      }
    });
  }

  Future<void> _submitCommunityReport({
    required String category,
    required String classificationMode,
  }) async {
    if (_isPersisting) return;

    setState(() {
      _isPersisting = true;
      _persistError = null;
    });

    final locationTag = widget.locationSource == ReportLocationSource.gps
        ? 'GPS-confirmed'
        : 'Manually selected';

    if (_isDemo) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ReportConfirmationScreen(
            reportType: widget.reportType,
            latitude: widget.latitude,
            longitude: widget.longitude,
            locationSource: widget.locationSource,
            detectedClass: category,
            classificationMode: classificationMode,
            reportId: 'DEMO-SIM-${DateTime.now().millisecondsSinceEpoch % 100000}',
            isDemoSimulation: true,
          ),
        ),
      );
      return;
    }

    try {
      final user = AuthService.instance.currentUser;
      final authorName = (user?.displayName?.trim().isNotEmpty == true)
          ? user!.displayName!.trim()
          : 'Community Member';
      final authorAvatar =
          authorName.isNotEmpty ? authorName[0].toUpperCase() : 'C';

      final neighborhoodId = MapProvider.instance.currentNeighborhoodId;
      final coordText =
          '(${widget.latitude.toStringAsFixed(4)}, ${widget.longitude.toStringAsFixed(4)})';

      late final String markerTitle;
      late final MarkerType markerType;
      late final PostType postType;
      late final String fallbackDesc;
      late final String feedContent;

      if (category == 'accident') {
        markerTitle = 'Road Hazard / Accident Reported';
        markerType = MarkerType.accident;
        postType = PostType.alert;
        fallbackDesc =
            'Community-reported accident/hazard ($locationTag). External emergency services were NOT automatically notified.';
        feedContent = widget.description.isNotEmpty
            ? '${widget.description}\n\nLocation: $coordText ($locationTag). Community report only.'
            : 'Community member reported a road accident/hazard at $coordText ($locationTag). Emergency services are not automatically notified.';
      } else if (category == 'construction') {
        markerTitle = 'Road Construction Reported';
        markerType = MarkerType.roadConstruction;
        postType = PostType.alert;
        fallbackDesc = 'Community-reported road construction ($locationTag).';
        feedContent = widget.description.isNotEmpty
            ? '${widget.description}\n\nLocation: $coordText ($locationTag). Community report only.'
            : 'Community member reported construction work at $coordText ($locationTag). Consider alternate routes.';
      } else {
        markerTitle = 'Waste Issue Reported';
        markerType = MarkerType.wasteCollection;
        postType = PostType.news;
        fallbackDesc =
            'Community-reported waste issue ($locationTag). Municipal authorities were NOT automatically notified.';
        feedContent = widget.description.isNotEmpty
            ? '${widget.description}\n\nLocation: $coordText ($locationTag). Community report only.'
            : 'Community member logged a waste issue at $coordText ($locationTag). Municipal authorities are not automatically notified.';
      }

      // Await atomic Firestore write before navigating to confirmation!
      final reportId = await FirestoreService.instance.addReportAndFeed(
        neighborhoodId: neighborhoodId,
        markerData: MapMarkerData(
          id: '',
          title: markerTitle,
          description: widget.description.isNotEmpty
              ? widget.description
              : fallbackDesc,
          position: LatLng(widget.latitude, widget.longitude),
          type: markerType,
          timestamp: DateTime.now(),
          reportedBy: authorName,
        ),
        feedData: FeedPost(
          id: '',
          authorName: authorName,
          authorAvatar: authorAvatar,
          content: feedContent,
          type: postType,
          timestamp: DateTime.now(),
          likes: 0,
          comments: 0,
          location: coordText,
        ),
      );

      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => ReportConfirmationScreen(
            reportType: widget.reportType,
            latitude: widget.latitude,
            longitude: widget.longitude,
            locationSource: widget.locationSource,
            detectedClass: category,
            classificationMode: classificationMode,
            reportId: reportId,
            isDemoSimulation: false,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isPersisting = false;
        _persistError =
            'Failed to save report to the database. Nothing was published. Please retry. ($e)';
      });
    }
  }

  String _statusTitle(ClassificationResult r) {
    switch (r.status) {
      case MlStatus.success:
        if (r.isNormalOrClean) {
          return 'No Issue Detected (${r.label})';
        }
        final pct = r.confidence != null
            ? ' (${(r.confidence! * 100).toStringAsFixed(0)}%)'
            : '';
        return 'AI Suggestion: ${r.label!.toUpperCase()}$pct';
      case MlStatus.lowConfidence:
        return 'Low-Confidence Classification';
      case MlStatus.modelUnavailable:
        return 'On-Device Model Unavailable';
      case MlStatus.unsupportedPlatform:
        return 'On-Device AI Not Available on Web';
      case MlStatus.inferenceError:
        return 'Classification Error';
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _classification;
    final canAutoSubmit = result != null &&
        result.isSuccess &&
        !result.isNormalOrClean &&
        _manualCategories.contains(result.label!.toLowerCase());

    return Scaffold(
      appBar: AppBar(title: const Text('Review Community Report')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.imageBytes != null) ...[
                  Center(
                    child: Container(
                      width: 240,
                      height: 240,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: AppColors.black, width: 3),
                        boxShadow: const [
                          BoxShadow(
                            color: AppColors.black,
                            blurRadius: 0,
                            offset: Offset(5, 5),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(17),
                        child: Image.memory(
                          widget.imageBytes!,
                          width: 240,
                          height: 240,
                          fit: BoxFit.cover,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                ],
                if (_analyzing) ...[
                  const Center(
                    child: CircularProgressIndicator(
                      color: AppColors.yellow,
                      strokeWidth: 4,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Running on-device check...',
                    textAlign: TextAlign.center,
                    style: AppTextStyles.headlineSmall
                        .copyWith(color: context.h.textPrimary),
                  ),
                ] else if (result != null) ...[
                  Container(
                    padding: const EdgeInsets.all(16),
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
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              result.isSuccess && !result.isNormalOrClean
                                  ? Icons.check_circle_outline_rounded
                                  : Icons.info_outline_rounded,
                              color: result.isSuccess && !result.isNormalOrClean
                                  ? AppColors.green
                                  : AppColors.yellow,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                _statusTitle(result),
                                style: AppTextStyles.labelLarge
                                    .copyWith(color: context.h.textPrimary),
                              ),
                            ),
                          ],
                        ),
                        if (result.message != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            result.message!,
                            style: AppTextStyles.bodySmall
                                .copyWith(color: context.h.textSecondary),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Text(
                          'Location: ${widget.latitude.toStringAsFixed(6)}, ${widget.longitude.toStringAsFixed(6)} '
                          '(${widget.locationSource == ReportLocationSource.gps ? "GPS-confirmed" : "Manually selected"})',
                          style: AppTextStyles.caption
                              .copyWith(color: context.h.textSecondary),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Manual category selector (always available when AI is unavailable,
                  // low-confidence, errored, or disagreed with by the reporter)
                  Text(
                    canAutoSubmit
                        ? 'Confirm or adjust category'
                        : 'Select category manually to submit',
                    style: AppTextStyles.labelLarge
                        .copyWith(color: context.h.textPrimary),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: _manualCategories.map((cat) {
                      final selected = _manualSelection == cat;
                      return ChoiceChip(
                        label: Text(cat[0].toUpperCase() + cat.substring(1)),
                        selected: selected,
                        selectedColor: AppColors.yellow,
                        onSelected: _isPersisting
                            ? null
                            : (_) => setState(() => _manualSelection = cat),
                      );
                    }).toList(),
                  ),

                  if (_persistError != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.red.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.red, width: 1.5),
                      ),
                      child: Text(
                        _persistError!,
                        style: AppTextStyles.bodySmall
                            .copyWith(color: AppColors.red),
                      ),
                    ),
                  ],

                  const SizedBox(height: 24),
                  SizedBox(
                    height: 54,
                    child: ElevatedButton(
                      onPressed: (_isPersisting || _manualSelection == null)
                          ? null
                          : () {
                              final mode = canAutoSubmit &&
                                      _manualSelection ==
                                          result.label!.toLowerCase()
                                  ? 'On-device AI suggestion (user confirmed)'
                                  : 'Manual selection';
                              _submitCommunityReport(
                                category: _manualSelection!,
                                classificationMode: mode,
                              );
                            },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.yellow,
                        foregroundColor: AppColors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: const BorderSide(color: AppColors.black, width: 2),
                        ),
                      ),
                      child: _isPersisting
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColors.black,
                              ),
                            )
                          : Text(
                              _persistError != null
                                  ? 'Retry Submission'
                                  : (_isDemo
                                      ? 'Simulate Demo Report'
                                      : 'Publish Community Report'),
                            ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextButton(
                    onPressed: _isPersisting
                        ? null
                        : () => Navigator.of(context).pop(),
                    child: const Text('Cancel — Do Not Submit'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
