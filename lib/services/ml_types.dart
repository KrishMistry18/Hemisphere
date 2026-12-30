/// Shared, platform-independent ML status and result types.
///
/// Guarantees callers explicitly distinguish valid classifications from
/// low-confidence predictions, unloaded models, unsupported platforms,
/// and inference failures — never collapsing errors into "No issue" or
/// successful detections.
enum MlStatus {
  success,
  lowConfidence,
  modelUnavailable,
  unsupportedPlatform,
  inferenceError,
}

class ClassificationResult {
  final MlStatus status;
  final String? label;
  final double? confidence;
  final String? message;

  const ClassificationResult({
    required this.status,
    this.label,
    this.confidence,
    this.message,
  });

  bool get isSuccess => status == MlStatus.success && label != null;

  bool get isNormalOrClean {
    if (!isSuccess) return false;
    final l = label!.toLowerCase();
    return l == 'normal' || l == 'clean';
  }
}

class EmissionModelResult {
  final MlStatus status;
  final double? co2GramsPerKm;
  final bool calibrationWarning;
  final String? message;

  const EmissionModelResult({
    required this.status,
    this.co2GramsPerKm,
    this.calibrationWarning = false,
    this.message,
  });

  bool get isUsable =>
      status == MlStatus.success &&
      co2GramsPerKm != null &&
      co2GramsPerKm!.isFinite &&
      co2GramsPerKm! >= 0;
}

class TensorSpecValidator {
  TensorSpecValidator._();

  /// Validates an exact tensor shape match (e.g. `[1, 224, 224, 3]`).
  static bool matchesShape(List<int> actual, List<int> expected) {
    if (actual.length != expected.length) return false;
    for (var i = 0; i < actual.length; i++) {
      if (actual[i] != expected[i]) return false;
    }
    return true;
  }

  /// Validates finite softmax-like probabilities and selects argmax against [threshold].
  static ClassificationResult interpretProbabilities(
    List<double> probabilities,
    List<String> labels, {
    double threshold = 0.70,
  }) {
    if (probabilities.length != labels.length || probabilities.isEmpty) {
      return const ClassificationResult(
        status: MlStatus.inferenceError,
        message: 'Unexpected model output dimensions.',
      );
    }

    var maxProb = double.negativeInfinity;
    var maxIndex = -1;
    for (var i = 0; i < probabilities.length; i++) {
      final p = probabilities[i];
      if (!p.isFinite || p < 0.0 || p > 1.001) {
        return const ClassificationResult(
          status: MlStatus.inferenceError,
          message: 'Model returned invalid probability values.',
        );
      }
      if (p > maxProb) {
        maxProb = p;
        maxIndex = i;
      }
    }

    if (maxIndex < 0) {
      return const ClassificationResult(
        status: MlStatus.inferenceError,
        message: 'Could not determine classification result.',
      );
    }

    if (maxProb < threshold) {
      return ClassificationResult(
        status: MlStatus.lowConfidence,
        label: labels[maxIndex],
        confidence: maxProb,
        message:
            'Low confidence (${(maxProb * 100).toStringAsFixed(0)}%). Please select the category manually or retry.',
      );
    }

    return ClassificationResult(
      status: MlStatus.success,
      label: labels[maxIndex],
      confidence: maxProb,
    );
  }
}
