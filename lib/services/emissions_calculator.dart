/// Pure-Dart, API-free emissions estimator used on Web and as the transparent
/// fallback whenever native TFLite models are unavailable or uncalibrated.
///
/// FORMULA & ASSUMPTIONS (ILLUSTRATIVE HEURISTIC ESTIMATES ONLY):
///   baseFactor (g CO₂/km, illustrative mid-size car reference):
///     - petrol:     165 g/km   (illustrative; cf. UK DESNZ medium petrol ~174 g/km, EPA fleet avg ~255 g/km incl. light trucks)
///     - diesel:     155 g/km   (illustrative; cf. UK DESNZ medium diesel ~172 g/km)
///     - hybrid:     105 g/km   (illustrative; cf. UK DESNZ medium hybrid ~117 g/km)
///     - ethanolE85: 140 g/km   (illustrative heuristic; varies widely with blend & feedstock)
///     - electric:     0 g/km   (direct tailpipe CO₂ only; excludes upstream grid & lifecycle emissions)
///   engineScale = 0.65 + (clamp(engineSizeL, 0.1, 8.0) / 2.0) * 0.35
///     (equals 1.00 at 2.0 L; illustrative heuristic, NOT empirically fitted)
///   ageMultiplier = 1.0 + clamp((referenceYear - vehicleYear) * 0.01, 0.0, 0.40)
///     (illustrative +1%/yr heuristic for combustion vehicles, capped at +40%; NOT an ML model)
///
/// Reference context:
///   - U.S. EPA Greenhouse Gas Emissions from a Typical Passenger Vehicle:
///     https://www.epa.gov/greenvehicles/greenhouse-gas-emissions-typical-passenger-vehicle
///   - UK DESNZ Government Greenhouse Gas Conversion Factors (passenger cars):
///     https://www.gov.uk/government/collections/government-conversion-factors-for-company-reporting
///
/// NOT a certified emissions inventory, lifecycle assessment, or regulatory figure.
enum VehicleFuelType {
  petrol,
  diesel,
  hybrid,
  electric,
  ethanolE85,
}

extension VehicleFuelTypeExt on VehicleFuelType {
  String get displayName {
    switch (this) {
      case VehicleFuelType.petrol:
        return 'Petrol / Gasoline';
      case VehicleFuelType.diesel:
        return 'Diesel';
      case VehicleFuelType.hybrid:
        return 'Hybrid';
      case VehicleFuelType.electric:
        return 'Electric (tailpipe 0)';
      case VehicleFuelType.ethanolE85:
        return 'Ethanol / E85';
    }
  }

  /// Fuel code expected by `emissions_model.tflite`.
  int get originalModelCode {
    switch (this) {
      case VehicleFuelType.petrol:
        return 0;
      case VehicleFuelType.diesel:
        return 2;
      case VehicleFuelType.hybrid:
        return 1;
      case VehicleFuelType.electric:
        return 4;
      case VehicleFuelType.ethanolE85:
        return 3;
    }
  }

  /// Fuel code expected by `emissions_model_2.tflite`.
  int get secondaryModelCode {
    switch (this) {
      case VehicleFuelType.electric:
        return 0;
      case VehicleFuelType.hybrid:
        return 1;
      case VehicleFuelType.petrol:
      case VehicleFuelType.ethanolE85:
        return 2;
      case VehicleFuelType.diesel:
        return 3;
    }
  }
}

class EmissionInput {
  final String vehicleLabel;
  final VehicleFuelType fuelType;
  final double engineSizeL;
  final int cylinders;
  final int vehicleYear;
  final double distanceKm;
  final bool distanceEstimatedFromTime;
  final double? avgSpeedKmh;
  final double? daysUsed;
  final double? hoursPerDay;

  const EmissionInput({
    required this.vehicleLabel,
    required this.fuelType,
    required this.engineSizeL,
    required this.cylinders,
    required this.vehicleYear,
    required this.distanceKm,
    this.distanceEstimatedFromTime = false,
    this.avgSpeedKmh,
    this.daysUsed,
    this.hoursPerDay,
  });

  int ageAtYear(int referenceYear) {
    final age = referenceYear - vehicleYear;
    return age < 0 ? 0 : age;
  }
}

class EmissionEstimateSummary {
  final double primaryKg;
  final double ageAdjustedKg;
  final double distanceKm;
  final int referenceYear;
  final double ageFactor;
  final double co2GramsPerKm;
  final String methodLabel;
  final String assumptionNote;
  final double? secondaryModelKg;
  final String? secondaryModelWarning;

  const EmissionEstimateSummary({
    required this.primaryKg,
    required this.ageAdjustedKg,
    required this.distanceKm,
    required this.referenceYear,
    required this.ageFactor,
    required this.co2GramsPerKm,
    required this.methodLabel,
    required this.assumptionNote,
    this.secondaryModelKg,
    this.secondaryModelWarning,
  });
}

class EmissionsCalculator {
  EmissionsCalculator._();

  static const double defaultAvgSpeedKmh = 30.0;
  static const int minYear = 1980;
  static const double maxDistanceKm = 1000000.0;

  /// Validates manual inputs and returns a user-facing error message if invalid.
  static String? validate({
    required VehicleFuelType fuelType,
    required double? engineSizeL,
    required int? cylinders,
    required int? vehicleYear,
    required bool useDirectDistance,
    required double? directDistanceKm,
    required double? daysUsed,
    required double? hoursPerDay,
    required double? avgSpeedKmh,
    int? referenceYear,
  }) {
    final nowYear = referenceYear ?? DateTime.now().year;

    if (engineSizeL == null || !engineSizeL.isFinite) {
      return 'Enter a valid finite engine size (L).';
    }
    if (fuelType == VehicleFuelType.electric) {
      if (engineSizeL != 0.0) {
        return 'Electric vehicles should use engine size 0.0 L.';
      }
      if (cylinders == null || cylinders != 0) {
        return 'Electric vehicles should use 0 cylinders.';
      }
    } else {
      if (engineSizeL <= 0.0 || engineSizeL > 8.0) {
        return 'Engine size must be between 0.1 and 8.0 L.';
      }
      if (cylinders == null || cylinders < 1 || cylinders > 16) {
        return 'Cylinders must be between 1 and 16.';
      }
    }

    if (vehicleYear == null ||
        vehicleYear < minYear ||
        vehicleYear > nowYear + 1) {
      return 'Vehicle year must be between $minYear and ${nowYear + 1}.';
    }

    if (useDirectDistance) {
      if (directDistanceKm == null ||
          !directDistanceKm.isFinite ||
          directDistanceKm <= 0 ||
          directDistanceKm > maxDistanceKm) {
        return 'Distance must be greater than 0 and at most ${maxDistanceKm.toInt()} km.';
      }
    } else {
      if (daysUsed == null || !daysUsed.isFinite || daysUsed <= 0 || daysUsed > 3650) {
        return 'Days used must be between 0.1 and 3650.';
      }
      if (hoursPerDay == null ||
          !hoursPerDay.isFinite ||
          hoursPerDay <= 0 ||
          hoursPerDay > 24) {
        return 'Hours per day must be between 0.01 and 24.';
      }
      if (avgSpeedKmh == null ||
          !avgSpeedKmh.isFinite ||
          avgSpeedKmh <= 0 ||
          avgSpeedKmh > 200) {
        return 'Average speed must be between 1 and 200 km/h.';
      }
      final dist = daysUsed * hoursPerDay * avgSpeedKmh;
      if (!dist.isFinite || dist <= 0 || dist > maxDistanceKm) {
        return 'Calculated distance exceeds supported range.';
      }
    }

    return null;
  }

  /// Deterministic tailpipe reference factor (g CO2 / km).
  ///
  /// Uses transparent base factors scaled modestly with engine displacement
  /// relative to a 2.0 L baseline (electric tailpipe emissions = 0 g/km;
  /// grid generation emissions are not included).
  static double estimateFactorGramsPerKm(
    VehicleFuelType fuelType,
    double engineSizeL,
  ) {
    if (fuelType == VehicleFuelType.electric) {
      return 0.0;
    }
    final clampedL = engineSizeL.clamp(0.1, 8.0);
    final sizeScale = 0.65 + (clampedL / 2.0) * 0.35;

    final double baseFactor;
    switch (fuelType) {
      case VehicleFuelType.petrol:
        baseFactor = 165.0;
        break;
      case VehicleFuelType.diesel:
        baseFactor = 155.0;
        break;
      case VehicleFuelType.hybrid:
        baseFactor = 105.0;
        break;
      case VehicleFuelType.ethanolE85:
        baseFactor = 140.0;
        break;
      case VehicleFuelType.electric:
        baseFactor = 0.0;
        break;
    }
    return (baseFactor * sizeScale).clamp(0.0, 1000.0);
  }

  /// Heuristic age adjustment: +1% per year older than [referenceYear]
  /// (capped at +40% to avoid runaway values on vintage vehicles).
  static double ageAdjustmentMultiplier(int vehicleYear, int referenceYear) {
    if (vehicleYear >= referenceYear) return 1.0;
    final yearsOld = referenceYear - vehicleYear;
    final penalty = (yearsOld * 0.01).clamp(0.0, 0.40);
    return 1.0 + penalty;
  }

  /// Computes a complete transparent estimate using the deterministic formula.
  static EmissionEstimateSummary estimateDeterministic(
    EmissionInput input, {
    int? referenceYear,
  }) {
    final refYear = referenceYear ?? DateTime.now().year;
    final co2PerKm =
        estimateFactorGramsPerKm(input.fuelType, input.engineSizeL);
    final ageMult = input.fuelType == VehicleFuelType.electric
        ? 1.0
        : ageAdjustmentMultiplier(input.vehicleYear, refYear);

    final baseKg = (co2PerKm * input.distanceKm) / 1000.0;
    final adjustedKg = baseKg * ageMult;

    final distNote = input.distanceEstimatedFromTime
        ? 'Distance estimated as ${input.distanceKm.toStringAsFixed(1)} km '
            '(${input.daysUsed?.toStringAsFixed(1)} days × '
            '${input.hoursPerDay?.toStringAsFixed(2)} hrs/day × '
            '${(input.avgSpeedKmh ?? defaultAvgSpeedKmh).toStringAsFixed(0)} km/h).'
        : 'Direct distance entered: ${input.distanceKm.toStringAsFixed(1)} km.';
    final fuelNote = input.fuelType == VehicleFuelType.electric
        ? 'Electric vehicles report 0 g/km tailpipe CO₂ (upstream electricity generation not included).'
        : 'Heuristic age adjustment applies +1%/year prior to $refYear (capped at +40%) and is not an independently trained ML model.';

    return EmissionEstimateSummary(
      primaryKg: baseKg,
      ageAdjustedKg: adjustedKg,
      distanceKm: input.distanceKm,
      referenceYear: refYear,
      ageFactor: ageMult,
      co2GramsPerKm: co2PerKm,
      methodLabel: 'Deterministic Tailpipe Emission-Factor Estimate',
      assumptionNote: '$distNote $fuelNote',
    );
  }
}
