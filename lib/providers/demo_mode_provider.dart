import 'package:flutter/foundation.dart';

/// Tracks whether the app is currently running in isolated read-only Demo Mode.
///
/// Demo Mode never reads private production user data, never creates Firestore
/// documents, and never launches real SMS/SOS intents.
class DemoModeProvider extends ValueNotifier<bool> {
  DemoModeProvider._() : super(false);

  static final DemoModeProvider instance = DemoModeProvider._();

  bool get isDemoMode => value;

  void enterDemo() {
    value = true;
  }

  void exitDemo() {
    value = false;
  }
}
