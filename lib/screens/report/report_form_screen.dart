import 'dart:typed_data';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';

import '../../providers/demo_mode_provider.dart';
import '../../theme/app_theme.dart';
import 'report_processing_screen.dart';

enum ReportType { accident, waste }

enum ReportLocationSource { none, gps, manual }

class ReportFormScreen extends StatefulWidget {
  final ReportType reportType;

  const ReportFormScreen({super.key, required this.reportType});

  @override
  State<ReportFormScreen> createState() => _ReportFormScreenState();
}

class _ReportFormScreenState extends State<ReportFormScreen> {
  final _descriptionController = TextEditingController();
  XFile? _capturedImage;
  Uint8List? _imageBytes;
  LatLng? _selectedLocation;
  ReportLocationSource _locationSource = ReportLocationSource.none;
  String? _locationError;
  bool _isFetchingLocation = false;
  bool _isSubmitting = false;

  bool get isAccident => widget.reportType == ReportType.accident;

  bool get _isDesktopOrWeb =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;

  @override
  void initState() {
    super.initState();
    if (!DemoModeProvider.instance.isDemoMode) {
      _fetchLocation();
    }
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    super.dispose();
  }

  Future<void> _fetchLocation() async {
    if (mounted) {
      setState(() {
        _isFetchingLocation = true;
        _locationError = null;
      });
    }
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        if (mounted) {
          setState(() {
            _locationError =
                'Location services are disabled. Enable GPS or pick a location manually on the map.';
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
            _locationError =
                'Location permission was denied. Select a location manually on the map before submitting.';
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
          _selectedLocation = LatLng(position.latitude, position.longitude);
          _locationSource = ReportLocationSource.gps;
          _locationError = null;
          _isFetchingLocation = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _locationError =
              'Could not determine GPS location. Retry or pick a location manually on the map.';
          _isFetchingLocation = false;
        });
      }
    }
  }

  Future<void> _openManualLocationPicker() async {
    final initial = _selectedLocation ?? const LatLng(19.0760, 72.8777);
    final picked = await Navigator.of(context).push<LatLng>(
      MaterialPageRoute(
        builder: (_) => _ManualLocationPickerScreen(initialCenter: initial),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _selectedLocation = picked;
        _locationSource = ReportLocationSource.manual;
        _locationError = null;
      });
    }
  }

  Future<void> _pickImage(ImageSource source) async {
    try {
      final picker = ImagePicker();
      final image = await picker.pickImage(
        source: source,
        imageQuality: 80,
        maxWidth: 1280,
      );
      if (image == null) return;
      final bytes = await image.readAsBytes();
      if (!mounted) return;
      setState(() {
        _capturedImage = image;
        _imageBytes = bytes;
      });
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not read selected image: $e')),
      );
    }
  }

  void _submitReport() {
    if (_isSubmitting) return;

    if (_selectedLocation == null ||
        _locationSource == ReportLocationSource.none) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'A GPS-confirmed or manually selected map location is required before submitting.',
          ),
        ),
      );
      return;
    }

    if (_imageBytes == null && !DemoModeProvider.instance.isDemoMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please capture or upload a photo.')),
      );
      return;
    }

    setState(() => _isSubmitting = true);

    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        builder: (_) => ReportProcessingScreen(
          reportType: widget.reportType,
          imageBytes: _imageBytes,
          imageName: _capturedImage?.name,
          latitude: _selectedLocation!.latitude,
          longitude: _selectedLocation!.longitude,
          locationSource: _locationSource,
          description: _descriptionController.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDemo = DemoModeProvider.instance.isDemoMode;
    final hasValidLocation =
        _selectedLocation != null && _locationSource != ReportLocationSource.none;

    return Scaffold(
      appBar: AppBar(
        title: Text(isAccident ? 'Report Hazard' : 'Report Waste'),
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
                if (isDemo) ...[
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
                      'DEMO MODE: Submitting creates a simulated preview only. Nothing is written to Firestore.',
                      style: AppTextStyles.labelLarge.copyWith(
                        color: AppColors.black,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
                // Honest scope banner
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: isAccident ? const Color(0xFFFFA07A) : AppColors.yellow,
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
                        child: Icon(
                          isAccident ? Icons.warning_rounded : Icons.eco_rounded,
                          color: AppColors.black,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(
                          'This creates a community map marker and feed post visible to neighbors. It does NOT automatically notify hospitals, police, or municipal authorities.',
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
                const SizedBox(height: 24),

                // Image section (uses Image.memory + XFile bytes — works on Web, Android, Desktop)
                Text(
                  isDemo ? 'Evidence Photo (Optional in Demo)' : 'Evidence Photo',
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: context.h.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                if (_imageBytes != null) ...[
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: AppColors.black, width: 3),
                      boxShadow: const [
                        BoxShadow(
                          color: AppColors.black,
                          blurRadius: 0,
                          offset: Offset(4, 4),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(13),
                      child: Stack(
                        children: [
                          Image.memory(
                            _imageBytes!,
                            width: double.infinity,
                            height: 220,
                            fit: BoxFit.cover,
                          ),
                          Positioned(
                            top: 8,
                            right: 8,
                            child: GestureDetector(
                              onTap: () => setState(() {
                                _capturedImage = null;
                                _imageBytes = null;
                              }),
                              child: Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppColors.yellow,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppColors.black,
                                    width: 2,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.close,
                                  color: AppColors.black,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: GestureDetector(
                          onTap: () => _pickImage(
                            _isDesktopOrWeb
                                ? ImageSource.gallery
                                : ImageSource.camera,
                          ),
                          child: Container(
                            height: 150,
                            decoration: BoxDecoration(
                              color: AppColors.white,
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
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: AppColors.yellow,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: AppColors.black,
                                      width: 2,
                                    ),
                                  ),
                                  child: Icon(
                                    _isDesktopOrWeb
                                        ? Icons.photo_library_rounded
                                        : Icons.camera_alt_rounded,
                                    color: AppColors.black,
                                    size: 28,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _isDesktopOrWeb ? 'Upload Photo' : 'Open Camera',
                                  style: AppTextStyles.labelLarge
                                      .copyWith(color: AppColors.black),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (!_isDesktopOrWeb) ...[
                        const SizedBox(width: 16),
                        Expanded(
                          child: GestureDetector(
                            onTap: () => _pickImage(ImageSource.gallery),
                            child: Container(
                              height: 150,
                              decoration: BoxDecoration(
                                color: AppColors.white,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: AppColors.black,
                                  width: 2,
                                ),
                                boxShadow: const [
                                  BoxShadow(
                                    color: AppColors.black,
                                    blurRadius: 0,
                                    offset: Offset(4, 4),
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: AppColors.green,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: AppColors.black,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.photo_library_rounded,
                                      color: AppColors.black,
                                      size: 28,
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Gallery',
                                    style: AppTextStyles.labelLarge
                                        .copyWith(color: AppColors.black),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
                const SizedBox(height: 24),

                // Location section — NO hardcoded fallback!
                Text(
                  'Location (Required)',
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
                    border: Border.all(
                      color: hasValidLocation ? AppColors.black : AppColors.red,
                      width: 2,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: AppColors.black,
                        blurRadius: 0,
                        offset: Offset(2, 2),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: hasValidLocation
                                  ? (_locationSource == ReportLocationSource.gps
                                      ? AppColors.green
                                      : AppColors.yellow)
                                  : AppColors.red.withValues(alpha: 0.2),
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
                                    hasValidLocation
                                        ? (_locationSource ==
                                                ReportLocationSource.gps
                                            ? Icons.gps_fixed_rounded
                                            : Icons.edit_location_alt_rounded)
                                        : Icons.location_off_rounded,
                                    color: AppColors.black,
                                    size: 20,
                                  ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isFetchingLocation
                                      ? 'Fetching GPS coordinates...'
                                      : hasValidLocation
                                          ? (_locationSource ==
                                                  ReportLocationSource.gps
                                              ? 'GPS-Confirmed Location'
                                              : 'Manually Selected Location')
                                          : 'Location Required',
                                  style: AppTextStyles.labelLarge.copyWith(
                                    fontSize: 14,
                                    color: context.h.textPrimary,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  hasValidLocation
                                      ? '${_selectedLocation!.latitude.toStringAsFixed(6)}, ${_selectedLocation!.longitude.toStringAsFixed(6)}'
                                      : (_locationError ??
                                          'Use GPS or pick the exact spot on the map.'),
                                  style: AppTextStyles.caption.copyWith(
                                    color: hasValidLocation
                                        ? context.h.textSecondary
                                        : AppColors.red,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.refresh_rounded),
                            onPressed: _isFetchingLocation ? null : _fetchLocation,
                            tooltip: 'Retry GPS',
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _openManualLocationPicker,
                          icon: const Icon(Icons.map_rounded, size: 18),
                          label: Text(
                            hasValidLocation
                                ? 'Adjust Location on Map'
                                : 'Pick Location on Map',
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // Description
                Text(
                  'Description (Optional)',
                  style: AppTextStyles.headlineSmall.copyWith(
                    color: context.h.textPrimary,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: context.h.inputFill,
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
                    maxLength: 500,
                    style: AppTextStyles.bodyMedium
                        .copyWith(color: context.h.textPrimary),
                    decoration: InputDecoration(
                      filled: false,
                      hintText: isAccident
                          ? 'Describe the road hazard or construction...'
                          : 'Describe the waste issue (type, size, access)...',
                      hintStyle: AppTextStyles.bodyMedium
                          .copyWith(color: context.h.textCaption),
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: const EdgeInsets.all(16),
                    ),
                  ),
                ),
                const SizedBox(height: 28),

                // Submit button — explicitly disabled if location missing
                SizedBox(
                  width: double.infinity,
                  height: 58,
                  child: ElevatedButton(
                    onPressed: (_isSubmitting || !hasValidLocation)
                        ? null
                        : _submitReport,
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          isAccident ? const Color(0xFFFFA07A) : AppColors.yellow,
                      foregroundColor: AppColors.black,
                      disabledBackgroundColor: AppColors.grey300,
                      disabledForegroundColor: AppColors.grey700,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: const BorderSide(color: AppColors.black, width: 2.5),
                      ),
                      elevation: 0,
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: AppColors.black,
                            ),
                          )
                        : Text(
                            !hasValidLocation
                                ? 'Select Location to Continue'
                                : (isDemo
                                    ? 'Continue to Demo Review'
                                    : 'Review & Submit Community Report'),
                            style: AppTextStyles.buttonLarge.copyWith(
                              color: AppColors.black,
                              fontSize: 16,
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ManualLocationPickerScreen extends StatefulWidget {
  final LatLng initialCenter;
  const _ManualLocationPickerScreen({required this.initialCenter});

  @override
  State<_ManualLocationPickerScreen> createState() =>
      _ManualLocationPickerScreenState();
}

class _ManualLocationPickerScreenState
    extends State<_ManualLocationPickerScreen> {
  late LatLng _pin;

  @override
  void initState() {
    super.initState();
    _pin = widget.initialCenter;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pick Incident Location')),
      body: Stack(
        children: [
          FlutterMap(
            options: MapOptions(
              initialCenter: _pin,
              initialZoom: 14,
              onTap: (_, point) => setState(() => _pin = point),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.hemisphere.app',
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _pin,
                    width: 44,
                    height: 44,
                    child: const Icon(
                      Icons.location_pin,
                      color: AppColors.red,
                      size: 44,
                    ),
                  ),
                ],
              ),
            ],
          ),
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            child: Container(
              padding: const EdgeInsets.all(14),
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
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Tap the map to position the pin (marked as Manually Selected).',
                    style: AppTextStyles.caption
                        .copyWith(color: context.h.textSecondary),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${_pin.latitude.toStringAsFixed(6)}, ${_pin.longitude.toStringAsFixed(6)}',
                    style: AppTextStyles.labelLarge
                        .copyWith(color: context.h.textPrimary),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () => Navigator.of(context).pop(_pin),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.yellow,
                        foregroundColor: AppColors.black,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: AppColors.black, width: 2),
                        ),
                      ),
                      child: const Text('Confirm Manual Location'),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '© OpenStreetMap contributors',
                    style: AppTextStyles.caption
                        .copyWith(fontSize: 10, color: context.h.textCaption),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
