import 'package:flutter/foundation.dart';

/// Client-side vehicle lookup service for emissions logging.
///
/// SECURITY NOTE: Direct client-side calls to Groq (`api.groq.com`) using a
/// bundled `.env` `GROQ_API_KEY` have been disabled so private API keys are
/// never embedded in web or mobile application bundles.
///
/// To re-enable Groq-powered vehicle autocomplete and spec lookup, route
/// requests through a dedicated server-side endpoint that holds `GROQ_API_KEY`
/// in a server-only environment variable and enforces Firebase ID-token
/// authentication, input validation, and distributed rate limiting.
class EmissionsApiService {
  // Preserves the existing fallback behavior (`[]`) when no backend proxy is configured.
  Future<List<Map<String, dynamic>>> searchVehicles(String query) async {
    if (query.trim().isEmpty) return [];

    if (kDebugMode) {
      debugPrint(
        'EmissionsApiService.searchVehicles: disabled on client until a '
        'server-side authenticated Groq proxy is configured.',
      );
    }
    return [];
  }

  // Preserves the existing fallback behavior (`null`) when no backend proxy is configured.
  Future<Map<String, dynamic>?> getVehicleSpecs(
    String model,
    String year,
  ) async {
    if (kDebugMode) {
      debugPrint(
        'EmissionsApiService.getVehicleSpecs: disabled on client until a '
        'server-side authenticated Groq proxy is configured.',
      );
    }
    return null;
  }
}
