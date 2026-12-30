import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/demo_mode_provider.dart';
import '../../services/firestore_service.dart';
import '../../theme/app_theme.dart';

class SosFormScreen extends StatefulWidget {
  const SosFormScreen({super.key});

  @override
  State<SosFormScreen> createState() => _SosFormScreenState();
}

class _SosFormScreenState extends State<SosFormScreen> {
  final _descriptionController = TextEditingController();
  Position? _currentPosition;
  String? _locationError;
  bool _isFetchingLocation = false;
  bool _isSubmitting = false;

  bool get _isDemo => DemoModeProvider.instance.isDemoMode;

  bool get _smsSupportedPlatform =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  void initState() {
    super.initState();
    if (!_isDemo) {
      _fetchLocation();
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _fetchLocation() async {
    setState(() {
      _isFetchingLocation = true;
      _locationError = null;
    });
    try {
      final enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        if (mounted) {
          setState(() {
            _locationError = 'Location services are disabled. Enable GPS and retry.';
            _isFetchingLocation = false;
          });
        }
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever ||
          permission == LocationPermission.denied) {
        if (mounted) {
          setState(() {
            _currentPosition = null;
            _locationError =
                'Location permission denied. A GPS snapshot is required to attach coordinates.';
            _isFetchingLocation = false;
          });
        }
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (mounted) {
        setState(() {
          _currentPosition = position;
          _locationError = null;
          _isFetchingLocation = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _locationError = 'Could not read GPS location. Tap refresh to try again.';
          _isFetchingLocation = false;
        });
      }
    }
  }

  String _composeMessage() {
    final desc = _descriptionController.text.trim();
    if (_isDemo) {
      return 'DEMO ONLY (not sent): Sample emergency draft. '
          'Location placeholder: 19.0760, 72.8777.'
          '${desc.isNotEmpty ? '\nDetails: $desc' : ''}';
    }
    final mapLink =
        'https://maps.google.com/?q=${_currentPosition!.latitude},${_currentPosition!.longitude}';
    return 'SOS — I need assistance. One-time GPS snapshot: $mapLink'
        '${desc.isNotEmpty ? '\n\nDetails: $desc' : ''}';
  }

  Future<void> _copyDraftMessage() async {
    if (!_isDemo && _currentPosition == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Acquire GPS location first to copy coordinates.')),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: _composeMessage()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Draft message copied. Send it via your phone or SMS app.'),
      ),
    );
  }

  Future<void> _openSmsComposer() async {
    if (_isSubmitting) return;

    if (_isDemo) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('DEMO MODE: Real SMS composition is disabled.'),
        ),
      );
      return;
    }

    if (!_smsSupportedPlatform) {
      await _copyDraftMessage();
      return;
    }

    if (_currentPosition == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please wait for a GPS location snapshot.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    try {
      final profile = await FirestoreService.instance.getProfile();
      final String emergencyContact =
          (profile?['emergencyContact'] as String?)?.trim() ?? '';

      if (emergencyContact.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Emergency contact is not set. Add one in Edit Profile first.',
            ),
            duration: Duration(seconds: 4),
          ),
        );
        return;
      }

      final body = _composeMessage();
      final url = Uri.parse(
        'sms:$emergencyContact?body=${Uri.encodeComponent(body)}',
      );
      if (await canLaunchUrl(url)) {
        await launchUrl(url);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'SMS composer opened. Review and tap Send in your SMS app — Hemisphere cannot confirm delivery.',
            ),
            duration: Duration(seconds: 5),
          ),
        );
      } else {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Could not open an SMS app on this device. You can copy the draft message instead.',
            ),
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error preparing SOS draft: $e')),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canAct = _isDemo || _currentPosition != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Prepare SOS Draft'),
        backgroundColor: AppColors.red,
        foregroundColor: AppColors.black,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => Navigator.of(context).pop(),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_isDemo)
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
                      'DEMO MODE: Private emergency contacts are never loaded and SMS launching is disabled.',
                      style: AppTextStyles.labelLarge
                          .copyWith(color: AppColors.black, fontSize: 12),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.red,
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
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.white,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.black, width: 2),
                        ),
                        child: const Icon(
                          Icons.sms_outlined,
                          color: AppColors.black,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'This opens your device SMS app with a drafted message and a one-time GPS snapshot. '
                          'It does NOT guarantee SMS transmission, emergency dispatch, or continuous live-location tracking.',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: AppColors.black,
                            fontWeight: FontWeight.w600,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (!_smsSupportedPlatform) ...[
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.yellowLight,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.black, width: 1.5),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.info_outline, color: AppColors.black),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Direct SMS composition is not supported on web or desktop. Use a mobile device, or copy the draft message below.',
                            style: AppTextStyles.caption.copyWith(
                              color: AppColors.black,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Text(
                  'Location Snapshot',
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: context.h.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: context.h.card,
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
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: _isDemo
                              ? AppColors.yellow
                              : (_currentPosition != null
                                  ? AppColors.green
                                  : AppColors.red.withValues(alpha: 0.25)),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: AppColors.black, width: 2),
                        ),
                        child: _isFetchingLocation
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppColors.black,
                                ),
                              )
                            : Icon(
                                _isDemo || _currentPosition != null
                                    ? Icons.gps_fixed_rounded
                                    : Icons.location_off_rounded,
                                color: AppColors.black,
                                size: 22,
                              ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isDemo
                                  ? 'Simulated Location (Demo)'
                                  : _currentPosition != null
                                      ? 'One-Time GPS Snapshot Ready'
                                      : (_isFetchingLocation
                                          ? 'Fetching GPS...'
                                          : 'GPS Unavailable'),
                              style: AppTextStyles.bodyMedium.copyWith(
                                color: context.h.textPrimary,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _isDemo
                                  ? '19.0760, 72.8777 (fictional placeholder)'
                                  : _currentPosition != null
                                      ? '${_currentPosition!.latitude.toStringAsFixed(5)}, ${_currentPosition!.longitude.toStringAsFixed(5)}'
                                      : (_locationError ?? 'Waiting for GPS snapshot'),
                              style: AppTextStyles.caption.copyWith(
                                color: _currentPosition != null || _isDemo
                                    ? context.h.textSecondary
                                    : AppColors.red,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!_isDemo)
                        IconButton(
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: _isFetchingLocation ? null : _fetchLocation,
                          tooltip: 'Refresh GPS',
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  'Message Details (Optional)',
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: context.h.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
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
                  child: TextField(
                    controller: _descriptionController,
                    maxLines: 4,
                    maxLength: 300,
                    style: AppTextStyles.bodyMedium
                        .copyWith(color: context.h.textPrimary),
                    decoration: InputDecoration(
                      hintText:
                          'Add brief context (e.g., car broke down near gate)...',
                      hintStyle: AppTextStyles.bodyMedium
                          .copyWith(color: context.h.textSecondary),
                      filled: true,
                      fillColor: context.h.card,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.all(16),
                    ),
                  ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  height: 54,
                  child: ElevatedButton.icon(
                    onPressed: (_isSubmitting || !canAct) ? null : _openSmsComposer,
                    icon: Icon(
                      _isDemo
                          ? Icons.science_rounded
                          : (_smsSupportedPlatform
                              ? Icons.sms_rounded
                              : Icons.copy_rounded),
                    ),
                    label: Text(
                      _isDemo
                          ? 'Preview Only (SMS Disabled)'
                          : (_smsSupportedPlatform
                              ? 'Open SMS Composer'
                              : 'Copy Draft Message'),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.red,
                      foregroundColor: AppColors.black,
                      disabledBackgroundColor: AppColors.grey300,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: AppColors.black, width: 2),
                      ),
                    ),
                  ),
                ),
                if (_smsSupportedPlatform && !_isDemo && _currentPosition != null) ...[
                  const SizedBox(height: 10),
                  Center(
                    child: TextButton.icon(
                      onPressed: _copyDraftMessage,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: const Text('Copy Draft Instead'),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
