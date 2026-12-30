import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../providers/demo_mode_provider.dart';
import '../../services/emissions_calculator.dart';
import '../../services/firestore_service.dart';
import '../../services/ml_service.dart';
import '../../theme/app_theme.dart';
import 'emission_result_screen.dart';

class EmissionLoggerScreen extends StatefulWidget {
  const EmissionLoggerScreen({super.key});

  @override
  State<EmissionLoggerScreen> createState() => _EmissionLoggerScreenState();
}

class _EmissionLoggerScreenState extends State<EmissionLoggerScreen> {
  final _mlService = MLService();

  final _modelCtrl = TextEditingController();
  final _yearCtrl = TextEditingController(text: '2020');
  final _engineCtrl = TextEditingController(text: '1.5');
  final _cylindersCtrl = TextEditingController(text: '4');
  final _distanceCtrl = TextEditingController(text: '15');
  final _daysUsedCtrl = TextEditingController(text: '5');
  final _hoursPerDayCtrl = TextEditingController(text: '1');
  final _avgSpeedCtrl = TextEditingController(
    text: EmissionsCalculator.defaultAvgSpeedKmh.toStringAsFixed(0),
  );

  VehicleFuelType _fuelType = VehicleFuelType.petrol;
  bool _useDirectDistance = true;
  bool _isLoading = false;
  String? _validationError;

  bool get _isDemo => DemoModeProvider.instance.isDemoMode;

  @override
  void initState() {
    super.initState();
    _mlService.init();
  }

  @override
  void dispose() {
    _modelCtrl.dispose();
    _yearCtrl.dispose();
    _engineCtrl.dispose();
    _cylindersCtrl.dispose();
    _distanceCtrl.dispose();
    _daysUsedCtrl.dispose();
    _hoursPerDayCtrl.dispose();
    _avgSpeedCtrl.dispose();
    _mlService.dispose();
    super.dispose();
  }

  void _onFuelChanged(VehicleFuelType? next) {
    if (next == null) return;
    setState(() {
      _fuelType = next;
      if (next == VehicleFuelType.electric) {
        _engineCtrl.text = '0.0';
        _cylindersCtrl.text = '0';
      } else {
        if (double.tryParse(_engineCtrl.text.trim()) == 0.0) {
          _engineCtrl.text = '1.5';
        }
        if (int.tryParse(_cylindersCtrl.text.trim()) == 0) {
          _cylindersCtrl.text = '4';
        }
      }
      _validationError = null;
    });
  }

  Future<void> _calculateAndLog() async {
    if (_isLoading) return;

    final engineSize = double.tryParse(_engineCtrl.text.trim());
    final cylinders = int.tryParse(_cylindersCtrl.text.trim());
    final year = int.tryParse(_yearCtrl.text.trim());
    final directDist = double.tryParse(_distanceCtrl.text.trim());
    final days = double.tryParse(_daysUsedCtrl.text.trim());
    final hours = double.tryParse(_hoursPerDayCtrl.text.trim());
    final avgSpeed = double.tryParse(_avgSpeedCtrl.text.trim());

    final error = EmissionsCalculator.validate(
      fuelType: _fuelType,
      engineSizeL: engineSize,
      cylinders: cylinders,
      vehicleYear: year,
      useDirectDistance: _useDirectDistance,
      directDistanceKm: directDist,
      daysUsed: days,
      hoursPerDay: hours,
      avgSpeedKmh: avgSpeed,
    );

    if (error != null) {
      setState(() => _validationError = error);
      return;
    }

    setState(() {
      _isLoading = true;
      _validationError = null;
    });

    final nowYear = DateTime.now().year;
    final distanceKm =
        _useDirectDistance ? directDist! : (days! * hours! * avgSpeed!);
    final label = _modelCtrl.text.trim().isNotEmpty
        ? _modelCtrl.text.trim()
        : '${_fuelType.displayName} (${engineSize!.toStringAsFixed(1)}L)';

    final input = EmissionInput(
      vehicleLabel: label,
      fuelType: _fuelType,
      engineSizeL: engineSize!,
      cylinders: cylinders!,
      vehicleYear: year!,
      distanceKm: distanceKm,
      distanceEstimatedFromTime: !_useDirectDistance,
      avgSpeedKmh: _useDirectDistance ? null : avgSpeed,
      daysUsed: _useDirectDistance ? null : days,
      hoursPerDay: _useDirectDistance ? null : hours,
    );

    // Start from transparent deterministic emission-factor calculation (works on Web + Native).
    EmissionEstimateSummary summary = EmissionsCalculator.estimateDeterministic(
      input,
      referenceYear: nowYear,
    );

    // On native builds with loaded TFLite artifacts, run the genuine primary MLP model.
    if (_mlService.isSupportedPlatform && _mlService.hasPrimaryEmissionsModel) {
      final primaryMl = await _mlService.predictEmissionsOriginal(
        engineSizeL: input.engineSizeL,
        cylinders: input.cylinders,
        fuelTypeCode: input.fuelType.originalModelCode,
      );

      final secondaryMl = await _mlService.predictEmissionsSecondary(
        engineSizeL: input.engineSizeL,
        vehicleAge: input.ageAtYear(nowYear),
        fuelTypeNewVersion: input.fuelType.secondaryModelCode,
      );

      if (primaryMl.isUsable) {
        final baseKg = (primaryMl.co2GramsPerKm! * distanceKm) / 1000.0;
        final ageMult = input.fuelType == VehicleFuelType.electric
            ? 1.0
            : EmissionsCalculator.ageAdjustmentMultiplier(year, nowYear);
        final secondaryKg = secondaryMl.isUsable
            ? (secondaryMl.co2GramsPerKm! * distanceKm) / 1000.0
            : null;
        final distNote = _useDirectDistance
            ? 'Direct distance entered: ${distanceKm.toStringAsFixed(1)} km.'
            : 'Distance estimated as ${distanceKm.toStringAsFixed(1)} km ($days days × $hours hrs/day × ${avgSpeed!.toStringAsFixed(0)} km/h).';

        summary = EmissionEstimateSummary(
          primaryKg: baseKg,
          ageAdjustedKg: baseKg * ageMult,
          distanceKm: distanceKm,
          referenceYear: nowYear,
          ageFactor: ageMult,
          co2GramsPerKm: primaryMl.co2GramsPerKm!,
          methodLabel: 'On-Device TFLite MLP (emissions_model.tflite)',
          assumptionNote:
              '$distNote Heuristic age adjustment applies +1%/year before $nowYear (capped at +40%) and is NOT an independently trained model. Original training dataset/evaluation metrics are not committed in this repository.',
          secondaryModelKg: secondaryKg,
          secondaryModelWarning: secondaryMl.calibrationWarning
              ? secondaryMl.message
              : (secondaryMl.isUsable
                  ? 'Comparison output from emissions_model_2.tflite (training calibration unverified; excluded from primary total).'
                  : null),
        );
      }
    }

    if (!_isDemo) {
      try {
        await FirestoreService.instance.logVehicleEmission(
          totalEmissionGrams: summary.ageAdjustedKg * 1000.0,
          model: label,
          year: year.toString(),
          daysUsed: _useDirectDistance ? 1.0 : days!,
          hoursPerDay: _useDirectDistance
              ? (distanceKm / EmissionsCalculator.defaultAvgSpeedKmh)
              : hours!,
          distanceKm: distanceKm,
          fuelType: _fuelType.name,
          method: summary.methodLabel,
        );
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _isLoading = false;
          _validationError =
              'Calculated successfully, but failed to save to Firestore. Please retry. ($e)';
        });
        return;
      }
    }

    if (!mounted) return;
    setState(() => _isLoading = false);

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => EmissionResultScreen(
          summary: summary,
          vehicleLabel: label,
          isDemoSimulation: _isDemo,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: context.h.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Log Emissions',
          style: AppTextStyles.headlineMedium
              .copyWith(color: context.h.textPrimary),
        ),
        iconTheme: IconThemeData(color: context.h.textPrimary),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_isDemo)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.yellow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.black, width: 2),
                    ),
                    child: Text(
                      'DEMO MODE: Calculations run locally and are NOT saved to Firestore.',
                      style: AppTextStyles.labelLarge
                          .copyWith(color: AppColors.black, fontSize: 12),
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.green.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: AppColors.green.withValues(alpha: 0.45),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.directions_car_rounded,
                        color: AppColors.green,
                        size: 28,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _mlService.isSupportedPlatform
                              ? 'Enter vehicle specs manually (optional Groq AI lookup is disabled to keep private API keys out of client builds). Native Android uses on-device TFLite MLP when available with transparent factor fallback.'
                              : 'Enter vehicle specs manually. On web, Hemisphere uses a transparent deterministic tailpipe emission-factor formula (native TFLite and optional Groq lookup are disabled on web).',
                          style: AppTextStyles.bodySmall.copyWith(
                            color: context.h.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 22),

                _buildLabel('Vehicle Name / Model (Optional)'),
                _buildField(_modelCtrl, 'e.g. Honda Civic 2020'),
                const SizedBox(height: 16),

                _buildLabel('Fuel Type'),
                _buildDropdown<VehicleFuelType>(
                  value: _fuelType,
                  items: VehicleFuelType.values
                      .map(
                        (f) => DropdownMenuItem(
                          value: f,
                          child: Text(
                            f.displayName,
                            style: TextStyle(color: context.h.textPrimary),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _onFuelChanged,
                ),
                const SizedBox(height: 16),

                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildLabel('Engine Size (L)'),
                          _buildField(
                            _engineCtrl,
                            _fuelType == VehicleFuelType.electric ? '0.0' : '1.5',
                            decimal: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildLabel('Cylinders'),
                          _buildField(
                            _cylindersCtrl,
                            _fuelType == VehicleFuelType.electric ? '0' : '4',
                            integerOnly: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _buildLabel('Model Year'),
                          _buildField(_yearCtrl, '2020', integerOnly: true),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                _buildLabel('Distance Input Method'),
                Row(
                  children: [
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Direct Distance (km)'),
                        selected: _useDirectDistance,
                        selectedColor: AppColors.yellow,
                        onSelected: (_) =>
                            setState(() => _useDirectDistance = true),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ChoiceChip(
                        label: const Text('Estimate from Time'),
                        selected: !_useDirectDistance,
                        selectedColor: AppColors.yellow,
                        onSelected: (_) =>
                            setState(() => _useDirectDistance = false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (_useDirectDistance) ...[
                  _buildLabel('Total Distance Driven (km)'),
                  _buildField(_distanceCtrl, 'e.g. 25', decimal: true),
                ] else ...[
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildLabel('Days Used'),
                            _buildField(_daysUsedCtrl, '5', decimal: true),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildLabel('Hrs / Day'),
                            _buildField(_hoursPerDayCtrl, '1.5', decimal: true),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildLabel('Avg km/h'),
                            _buildField(_avgSpeedCtrl, '30', decimal: true),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Distance assumption: Days × Hrs/Day × Avg Speed (default 30 km/h city average, editable above).',
                    style: AppTextStyles.caption
                        .copyWith(color: context.h.textSecondary),
                  ),
                ],

                if (_validationError != null) ...[
                  const SizedBox(height: 16),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.red.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppColors.red, width: 1.5),
                    ),
                    child: Text(
                      _validationError!,
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.red),
                    ),
                  ),
                ],

                const SizedBox(height: 28),
                SizedBox(
                  height: 54,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _calculateAndLog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.green,
                      foregroundColor: AppColors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: AppColors.black, width: 2),
                      ),
                      elevation: 0,
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              color: AppColors.white,
                              strokeWidth: 2.5,
                            ),
                          )
                        : Text(
                            _isDemo
                                ? 'Calculate Preview (Demo)'
                                : 'Calculate & Save Estimate',
                            style: AppTextStyles.labelLarge.copyWith(
                              color: AppColors.white,
                              fontWeight: FontWeight.w800,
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

  Widget _buildLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6, left: 2),
        child: Text(
          text,
          style: AppTextStyles.labelMedium.copyWith(
            color: context.h.textSecondary,
            fontWeight: FontWeight.w600,
          ),
        ),
      );

  Widget _buildField(
    TextEditingController controller,
    String hint, {
    bool decimal = false,
    bool integerOnly = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: context.h.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.black, width: 2),
      ),
      child: TextField(
        controller: controller,
        keyboardType: integerOnly
            ? TextInputType.number
            : (decimal
                ? const TextInputType.numberWithOptions(decimal: true)
                : TextInputType.text),
        inputFormatters: integerOnly
            ? [FilteringTextInputFormatter.digitsOnly]
            : (decimal
                ? [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))]
                : null),
        style: AppTextStyles.bodyMedium.copyWith(color: context.h.textPrimary),
        decoration: InputDecoration(
          hintText: hint,
          filled: false,
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
        ),
      ),
    );
  }

  Widget _buildDropdown<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: context.h.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.black, width: 2),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: context.h.card,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
