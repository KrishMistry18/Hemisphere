import 'package:flutter_test/flutter_test.dart';
import 'package:hemisphere/services/emissions_calculator.dart';

void main() {
  group('EmissionsCalculator validation', () {
    test('accepts valid petrol direct distance input', () {
      final err = EmissionsCalculator.validate(
        fuelType: VehicleFuelType.petrol,
        engineSizeL: 1.5,
        cylinders: 4,
        vehicleYear: 2020,
        useDirectDistance: true,
        directDistanceKm: 25,
        daysUsed: null,
        hoursPerDay: null,
        avgSpeedKmh: null,
        referenceYear: 2026,
      );
      expect(err, isNull);
    });

    test('rejects NaN, infinite, zero, and out-of-range engine size', () {
      for (final bad in [double.nan, double.infinity, 0.0, -2.0, 9.5]) {
        final err = EmissionsCalculator.validate(
          fuelType: VehicleFuelType.petrol,
          engineSizeL: bad,
          cylinders: 4,
          vehicleYear: 2020,
          useDirectDistance: true,
          directDistanceKm: 10,
          daysUsed: null,
          hoursPerDay: null,
          avgSpeedKmh: null,
          referenceYear: 2026,
        );
        expect(err, isNotNull, reason: 'Expected rejection for $bad');
      }
    });

    test('enforces 0.0 L and 0 cylinders for electric vehicles', () {
      expect(
        EmissionsCalculator.validate(
          fuelType: VehicleFuelType.electric,
          engineSizeL: 0.0,
          cylinders: 0,
          vehicleYear: 2024,
          useDirectDistance: true,
          directDistanceKm: 20,
          daysUsed: null,
          hoursPerDay: null,
          avgSpeedKmh: null,
          referenceYear: 2026,
        ),
        isNull,
      );
      expect(
        EmissionsCalculator.validate(
          fuelType: VehicleFuelType.electric,
          engineSizeL: 1.5,
          cylinders: 0,
          vehicleYear: 2024,
          useDirectDistance: true,
          directDistanceKm: 20,
          daysUsed: null,
          hoursPerDay: null,
          avgSpeedKmh: null,
          referenceYear: 2026,
        ),
        isNotNull,
      );
    });

    test('rejects negative/invalid distance and out-of-range speed', () {
      expect(
        EmissionsCalculator.validate(
          fuelType: VehicleFuelType.diesel,
          engineSizeL: 2.0,
          cylinders: 4,
          vehicleYear: 2018,
          useDirectDistance: true,
          directDistanceKm: -5,
          daysUsed: null,
          hoursPerDay: null,
          avgSpeedKmh: null,
          referenceYear: 2026,
        ),
        isNotNull,
      );
      expect(
        EmissionsCalculator.validate(
          fuelType: VehicleFuelType.diesel,
          engineSizeL: 2.0,
          cylinders: 4,
          vehicleYear: 2018,
          useDirectDistance: false,
          directDistanceKm: null,
          daysUsed: 5,
          hoursPerDay: 2,
          avgSpeedKmh: 250,
          referenceYear: 2026,
        ),
        isNotNull,
      );
    });
  });

  group('EmissionsCalculator deterministic estimation', () {
    test('electric tailpipe CO2 is exactly zero', () {
      final summary = EmissionsCalculator.estimateDeterministic(
        const EmissionInput(
          vehicleLabel: 'EV Hatchback',
          fuelType: VehicleFuelType.electric,
          engineSizeL: 0.0,
          cylinders: 0,
          vehicleYear: 2020,
          distanceKm: 100,
        ),
        referenceYear: 2026,
      );
      expect(summary.primaryKg, 0.0);
      expect(summary.ageAdjustedKg, 0.0);
      expect(summary.ageFactor, 1.0);
    });

    test('uses dynamic reference year and caps age penalty at +40%', () {
      expect(EmissionsCalculator.ageAdjustmentMultiplier(2026, 2026), 1.0);
      expect(
        EmissionsCalculator.ageAdjustmentMultiplier(2021, 2026),
        closeTo(1.05, 1e-9),
      );
      expect(
        EmissionsCalculator.ageAdjustmentMultiplier(1950, 2026),
        closeTo(1.40, 1e-9),
      );
    });

    test('discloses time-based distance assumptions honestly', () {
      final summary = EmissionsCalculator.estimateDeterministic(
        const EmissionInput(
          vehicleLabel: 'Compact Car',
          fuelType: VehicleFuelType.petrol,
          engineSizeL: 2.0,
          cylinders: 4,
          vehicleYear: 2022,
          distanceKm: 60.0,
          distanceEstimatedFromTime: true,
          daysUsed: 2,
          hoursPerDay: 1,
          avgSpeedKmh: 30,
        ),
        referenceYear: 2026,
      );
      expect(summary.primaryKg, closeTo(9.9, 1e-6));
      expect(summary.ageAdjustedKg, closeTo(9.9 * 1.04, 1e-6));
      expect(summary.assumptionNote, contains('30 km/h'));
      expect(summary.assumptionNote, contains('2026'));
    });

    test('fuel model code mappings match documented TFLite schemas', () {
      expect(VehicleFuelType.petrol.originalModelCode, 0);
      expect(VehicleFuelType.diesel.originalModelCode, 2);
      expect(VehicleFuelType.electric.originalModelCode, 4);
      expect(VehicleFuelType.electric.secondaryModelCode, 0);
      expect(VehicleFuelType.petrol.secondaryModelCode, 2);
      expect(VehicleFuelType.diesel.secondaryModelCode, 3);
    });
  });
}
