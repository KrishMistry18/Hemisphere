import 'dart:typed_data';

import 'ml_types.dart';

export 'ml_types.dart';

/// Web implementation of [MLService].
///
/// TensorFlow Lite native interpreters (`dart:ffi`) are unsupported on web.
/// Every inference method returns [MlStatus.unsupportedPlatform] explicitly so
/// the UI offers honest manual incident reporting and deterministic emissions
/// estimation instead of pretending inference ran.
class MLService {
  bool get isSupportedPlatform => false;
  bool get hasSafetyModel => false;
  bool get hasGarbageModel => false;
  bool get hasPrimaryEmissionsModel => false;
  bool get hasSecondaryEmissionsModel => false;

  Future<void> init() async {}

  Future<ClassificationResult> predictSafety(Uint8List imageBytes) async {
    return const ClassificationResult(
      status: MlStatus.unsupportedPlatform,
      message:
          'On-device image classification is only available on native Android builds. Please select the incident category manually.',
    );
  }

  Future<ClassificationResult> predictGarbage(Uint8List imageBytes) async {
    return const ClassificationResult(
      status: MlStatus.unsupportedPlatform,
      message:
          'On-device image classification is only available on native Android builds. Please select the incident category manually.',
    );
  }

  Future<EmissionModelResult> predictEmissionsOriginal({
    required double engineSizeL,
    required int cylinders,
    required int fuelTypeCode,
  }) async {
    return const EmissionModelResult(
      status: MlStatus.unsupportedPlatform,
      message:
          'On-device TFLite emissions models are unavailable on web; using deterministic factor estimation.',
    );
  }

  Future<EmissionModelResult> predictEmissionsSecondary({
    required double engineSizeL,
    required int vehicleAge,
    required int fuelTypeNewVersion,
  }) async {
    return const EmissionModelResult(
      status: MlStatus.unsupportedPlatform,
      message:
          'On-device TFLite emissions models are unavailable on web.',
    );
  }

  void dispose() {}
}
