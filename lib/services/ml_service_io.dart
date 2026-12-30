import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';

import 'ml_types.dart';

export 'ml_types.dart';

/// Native (Android / iOS / desktop IO) TensorFlow Lite inference service.
///
/// Validates input/output tensor shapes and types on load, uses `Uint8List`
/// image bytes (zero `dart:io File` dependency), and always returns explicit
/// typed [MlStatus] outcomes so callers never confuse errors with detections.
class MLService {
  Interpreter? _safetyInterpreter;
  Interpreter? _garbageInterpreter;
  Interpreter? _emissionsInterpreterOriginal;
  Interpreter? _emissionsInterpreterNew;

  static const List<String> _safetyClasses = [
    'accident',
    'construction',
    'normal',
  ];
  static const List<String> _garbageClasses = ['clean', 'garbage'];

  static const List<int> _imageInputShape = [1, 224, 224, 3];
  static const List<int> _safetyOutputShape = [1, 3];
  static const List<int> _garbageOutputShape = [1, 2];
  static const List<int> _emissionInputShape = [1, 3];
  static const List<int> _emissionOutputShape = [1, 1];

  bool _initialized = false;
  bool get isSupportedPlatform => true;
  bool get hasSafetyModel => _safetyInterpreter != null;
  bool get hasGarbageModel => _garbageInterpreter != null;
  bool get hasPrimaryEmissionsModel => _emissionsInterpreterOriginal != null;
  bool get hasSecondaryEmissionsModel => _emissionsInterpreterNew != null;

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _safetyInterpreter = await _loadValidatedInterpreter(
      'assets/models/safety_model.tflite',
      expectedInput: _imageInputShape,
      expectedOutput: _safetyOutputShape,
    );
    _garbageInterpreter = await _loadValidatedInterpreter(
      'assets/models/garbage_classification_model.tflite',
      expectedInput: _imageInputShape,
      expectedOutput: _garbageOutputShape,
    );
    _emissionsInterpreterOriginal = await _loadValidatedInterpreter(
      'assets/models/emissions_model.tflite',
      expectedInput: _emissionInputShape,
      expectedOutput: _emissionOutputShape,
    );
    _emissionsInterpreterNew = await _loadValidatedInterpreter(
      'assets/models/emissions_model_2.tflite',
      expectedInput: _emissionInputShape,
      expectedOutput: _emissionOutputShape,
    );
  }

  Future<Interpreter?> _loadValidatedInterpreter(
    String assetPath, {
    required List<int> expectedInput,
    required List<int> expectedOutput,
  }) async {
    try {
      final interpreter = await Interpreter.fromAsset(assetPath);
      final inTensor = interpreter.getInputTensor(0);
      final outTensor = interpreter.getOutputTensor(0);
      if (!TensorSpecValidator.matchesShape(inTensor.shape, expectedInput) ||
          !TensorSpecValidator.matchesShape(outTensor.shape, expectedOutput) ||
          inTensor.type != TensorType.float32 ||
          outTensor.type != TensorType.float32) {
        debugPrint(
          'MLService: tensor mismatch for $assetPath '
          '(in=${inTensor.shape}/${inTensor.type}, out=${outTensor.shape}/${outTensor.type})',
        );
        interpreter.close();
        return null;
      }
      return interpreter;
    } catch (e) {
      debugPrint('MLService: failed to load $assetPath: $e');
      return null;
    }
  }

  Future<ClassificationResult> predictSafety(Uint8List imageBytes) async {
    if (_safetyInterpreter == null) {
      return const ClassificationResult(
        status: MlStatus.modelUnavailable,
        message: 'On-device safety model is unavailable on this build.',
      );
    }
    return _runImageClassifier(
      _safetyInterpreter!,
      imageBytes,
      _safetyClasses,
      numClasses: 3,
    );
  }

  Future<ClassificationResult> predictGarbage(Uint8List imageBytes) async {
    if (_garbageInterpreter == null) {
      return const ClassificationResult(
        status: MlStatus.modelUnavailable,
        message: 'On-device waste model is unavailable on this build.',
      );
    }
    return _runImageClassifier(
      _garbageInterpreter!,
      imageBytes,
      _garbageClasses,
      numClasses: 2,
    );
  }

  Future<ClassificationResult> _runImageClassifier(
    Interpreter interpreter,
    Uint8List imageBytes,
    List<String> labels, {
    required int numClasses,
  }) async {
    try {
      final input = await compute(_preProcessImageBytes, imageBytes);
      if (input == null) {
        return const ClassificationResult(
          status: MlStatus.inferenceError,
          message: 'Could not decode image bytes for classification.',
        );
      }
      final output = List.generate(1, (_) => List.filled(numClasses, 0.0));
      interpreter.run(input, output);
      final probs = output[0].map((v) => v.toDouble()).toList();
      return TensorSpecValidator.interpretProbabilities(probs, labels);
    } catch (e) {
      debugPrint('MLService image inference error: $e');
      return const ClassificationResult(
        status: MlStatus.inferenceError,
        message: 'On-device image classification failed.',
      );
    }
  }

  Future<EmissionModelResult> predictEmissionsOriginal({
    required double engineSizeL,
    required int cylinders,
    required int fuelTypeCode,
  }) async {
    if (_emissionsInterpreterOriginal == null) {
      return const EmissionModelResult(
        status: MlStatus.modelUnavailable,
        message: 'Primary emissions model is unavailable.',
      );
    }

    try {
      const double meanEngine = 3.1651;
      const double stdEngine = 1.3593;
      const double meanCylinders = 5.6234;
      const double stdCylinders = 1.8341;

      final input = [
        [
          (engineSizeL - meanEngine) / stdEngine,
          (cylinders - meanCylinders) / stdCylinders,
          fuelTypeCode.toDouble(),
        ],
      ];
      final output = [
        [0.0],
      ];
      _emissionsInterpreterOriginal!.run(input, output);

      final co2PerKm = output[0][0];
      if (!co2PerKm.isFinite || co2PerKm < 0 || co2PerKm > 1000) {
        return const EmissionModelResult(
          status: MlStatus.inferenceError,
          message: 'Primary emissions model returned an out-of-range value.',
        );
      }

      return EmissionModelResult(
        status: MlStatus.success,
        co2GramsPerKm: co2PerKm,
      );
    } catch (e) {
      debugPrint('Emissions prediction error (primary): $e');
      return const EmissionModelResult(
        status: MlStatus.inferenceError,
        message: 'Primary emissions model inference failed.',
      );
    }
  }

  Future<EmissionModelResult> predictEmissionsSecondary({
    required double engineSizeL,
    required int vehicleAge,
    required int fuelTypeNewVersion,
  }) async {
    if (_emissionsInterpreterNew == null) {
      return const EmissionModelResult(
        status: MlStatus.modelUnavailable,
        message: 'Secondary emissions model is unavailable.',
      );
    }

    try {
      const double meanEngine = 3.3639;
      const double stdEngine = 1.4967;
      const double meanAge = 14.4819;
      const double stdAge = 8.6033;

      final input = [
        [
          (engineSizeL - meanEngine) / stdEngine,
          (vehicleAge.toDouble() - meanAge) / stdAge,
          fuelTypeNewVersion.toDouble(),
        ],
      ];
      final output = [
        [0.0],
      ];
      _emissionsInterpreterNew!.run(input, output);

      final co2PerKm = output[0][0];
      if (!co2PerKm.isFinite || co2PerKm < 0 || co2PerKm > 1000) {
        return const EmissionModelResult(
          status: MlStatus.inferenceError,
          message: 'Secondary emissions model returned an out-of-range value.',
        );
      }

      // Flag unphysical EV prediction detected during FlatBuffer weight audit.
      final bool evWarning = fuelTypeNewVersion == 0 && co2PerKm > 25.0;
      return EmissionModelResult(
        status: MlStatus.success,
        co2GramsPerKm: co2PerKm,
        calibrationWarning: evWarning,
        message: evWarning
            ? 'Secondary model appears poorly calibrated for electric vehicles; value shown for transparency only and excluded from averages.'
            : 'Secondary artifact output is shown for comparison only (training dataset not committed in repository).',
      );
    } catch (e) {
      debugPrint('Emissions prediction error (secondary): $e');
      return const EmissionModelResult(
        status: MlStatus.inferenceError,
        message: 'Secondary emissions model inference failed.',
      );
    }
  }

  void dispose() {
    _safetyInterpreter?.close();
    _garbageInterpreter?.close();
    _emissionsInterpreterOriginal?.close();
    _emissionsInterpreterNew?.close();
    _safetyInterpreter = null;
    _garbageInterpreter = null;
    _emissionsInterpreterOriginal = null;
    _emissionsInterpreterNew = null;
  }
}

List<List<List<List<double>>>>? _preProcessImageBytes(Uint8List imageData) {
  final originalImage = img.decodeImage(imageData);
  if (originalImage == null) return null;
  final image = img.copyResize(originalImage, width: 224, height: 224);

  // Committed CNN graphs include an initial rescaling MUL op, so RGB values
  // are supplied in [0, 255] float32 range matching the graph signature.
  return List.generate(
    1,
    (_) => List.generate(
      224,
      (y) => List.generate(
        224,
        (x) {
          final pixel = image.getPixel(x, y);
          return [
            pixel.r.toDouble(),
            pixel.g.toDouble(),
            pixel.b.toDouble(),
          ];
        },
      ),
    ),
  );
}
