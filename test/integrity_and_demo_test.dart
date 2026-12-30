import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hemisphere/data/demo_data.dart';
import 'package:hemisphere/providers/demo_mode_provider.dart';
import 'package:hemisphere/screens/report/report_confirmation_screen.dart';
import 'package:hemisphere/screens/report/report_form_screen.dart';
import 'package:hemisphere/theme/app_theme.dart';

void main() {
  tearDown(() => DemoModeProvider.instance.exitDemo());

  group('Demo mode isolation', () {
    test('DemoData contains zero personal emails or official alert claims', () {
      expect(DemoData.profile.containsKey('email'), isFalse);
      expect(DemoData.profile.containsKey('phone'), isFalse);
      expect(DemoData.profile.containsKey('emergencyContact'), isFalse);
      expect(DemoData.profile.containsKey('homeLatitude'), isFalse);
      for (final m in DemoData.markers) {
        expect(m.title, contains('[DEMO]'));
        expect(m.reportedBy.toLowerCase(), isNot(contains('system alert')));
      }
      for (final e in DemoData.events) {
        expect(e.title, contains('[DEMO]'));
      }
    });

    test('DemoModeProvider toggles cleanly', () {
      expect(DemoModeProvider.instance.isDemoMode, isFalse);
      DemoModeProvider.instance.enterDemo();
      expect(DemoModeProvider.instance.isDemoMode, isTrue);
      DemoModeProvider.instance.exitDemo();
      expect(DemoModeProvider.instance.isDemoMode, isFalse);
    });
  });

  group('Reporting integrity UI', () {
    testWidgets('confirmation screen discloses no automatic authority alerts',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ReportConfirmationScreen(
            reportType: ReportType.accident,
            latitude: 19.0760,
            longitude: 72.8777,
            locationSource: ReportLocationSource.manual,
            detectedClass: 'accident',
            classificationMode: 'Manual selection',
            reportId: 'TEST-123',
          ),
        ),
      );

      expect(find.text('Community Report Saved'), findsOneWidget);
      expect(find.textContaining('Manually selected'), findsOneWidget);
      expect(
        find.textContaining('NOT automatically notified'),
        findsOneWidget,
      );
      expect(find.text('Nearest Hospital'), findsNothing);
      expect(find.text('Traffic Police'), findsNothing);
      expect(find.text('Municipal Cleaning Staff'), findsNothing);
      expect(find.text('Ward Officer'), findsNothing);
    });

    testWidgets('report form disables submission when location is missing',
        (tester) async {
      DemoModeProvider.instance.enterDemo();
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ReportFormScreen(reportType: ReportType.waste),
        ),
      );
      await tester.pump();

      expect(find.text('Select Location to Continue'), findsOneWidget);
      expect(find.textContaining('12.9716'), findsNothing);
      expect(find.textContaining('77.5946'), findsNothing);
    });
  });
}
