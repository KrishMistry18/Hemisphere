import 'package:flutter_test/flutter_test.dart';
import 'package:hemisphere/services/ml_types.dart';

void main() {
  group('TensorSpecValidator', () {
    test('validates exact input/output tensor shapes', () {
      expect(
        TensorSpecValidator.matchesShape([1, 224, 224, 3], [1, 224, 224, 3]),
        isTrue,
      );
      expect(
        TensorSpecValidator.matchesShape([1, 224, 224, 1], [1, 224, 224, 3]),
        isFalse,
      );
      expect(TensorSpecValidator.matchesShape([1, 3], [1, 2]), isFalse);
    });

    test('distinguishes high-confidence success from low-confidence', () {
      final ok = TensorSpecValidator.interpretProbabilities(
        [0.85, 0.10, 0.05],
        ['accident', 'construction', 'normal'],
      );
      expect(ok.status, MlStatus.success);
      expect(ok.label, 'accident');
      expect(ok.isSuccess, isTrue);
      expect(ok.isNormalOrClean, isFalse);

      final normal = TensorSpecValidator.interpretProbabilities(
        [0.05, 0.05, 0.90],
        ['accident', 'construction', 'normal'],
      );
      expect(normal.status, MlStatus.success);
      expect(normal.isNormalOrClean, isTrue);

      final low = TensorSpecValidator.interpretProbabilities(
        [0.45, 0.35, 0.20],
        ['accident', 'construction', 'normal'],
      );
      expect(low.status, MlStatus.lowConfidence);
      expect(low.isSuccess, isFalse);
      expect(low.isNormalOrClean, isFalse);
    });

    test('classifies NaN, out-of-range, and mismatched outputs as inferenceError', () {
      final nanRes = TensorSpecValidator.interpretProbabilities(
        [double.nan, 0.5],
        ['clean', 'garbage'],
      );
      expect(nanRes.status, MlStatus.inferenceError);
      expect(nanRes.isSuccess, isFalse);

      final mismatch = TensorSpecValidator.interpretProbabilities(
        [0.5, 0.5],
        ['accident', 'construction', 'normal'],
      );
      expect(mismatch.status, MlStatus.inferenceError);
    });
  });

  group('EmissionModelResult', () {
    test('rejects NaN, negative, and unavailable outputs', () {
      expect(
        const EmissionModelResult(
          status: MlStatus.success,
          co2GramsPerKm: 180.0,
        ).isUsable,
        isTrue,
      );
      expect(
        const EmissionModelResult(
          status: MlStatus.success,
          co2GramsPerKm: double.nan,
        ).isUsable,
        isFalse,
      );
      expect(
        const EmissionModelResult(
          status: MlStatus.success,
          co2GramsPerKm: -10.0,
        ).isUsable,
        isFalse,
      );
      expect(
        const EmissionModelResult(
          status: MlStatus.unsupportedPlatform,
          co2GramsPerKm: 0.0,
        ).isUsable,
        isFalse,
      );
    });
  });
}
