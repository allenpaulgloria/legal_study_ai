/// Lightweight local key-value persistence for user configuration.
///
/// Responsibility: Stores and loads the BYOK Gemini API key, custom public
/// jurisprudence endpoint URL, Material 3 [ThemeMode], and first-run seeding
/// flag via `SharedPreferences` without exposing raw storage keys to screens.
library;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sc_data_service.dart';

/// Immutable snapshot of user-configurable application settings.
class AppSettings {
  const AppSettings({
    this.geminiApiKey = '',
    this.endpointUrl = ScDataService.defaultLawPhilEndpoint,
    this.themeMode = ThemeMode.system,
    this.initialSeedDone = false,
  });

  final String geminiApiKey;
  final String endpointUrl;
  final ThemeMode themeMode;
  final bool initialSeedDone;

  bool get hasApiKey => geminiApiKey.trim().isNotEmpty;

  AppSettings copyWith({
    String? geminiApiKey,
    String? endpointUrl,
    ThemeMode? themeMode,
    bool? initialSeedDone,
  }) {
    return AppSettings(
      geminiApiKey: geminiApiKey ?? this.geminiApiKey,
      endpointUrl: endpointUrl ?? this.endpointUrl,
      themeMode: themeMode ?? this.themeMode,
      initialSeedDone: initialSeedDone ?? this.initialSeedDone,
    );
  }
}

/// Wrapper around `SharedPreferences` handling typed settings persistence.
class SettingsService {
  static const String _kApiKey = 'gemini_api_key';
  static const String _kEndpointUrl = 'jurisprudence_endpoint_url';
  static const String _kThemeMode = 'theme_mode';
  static const String _kSeeded = 'landmark_cases_seeded_v1';

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final apiKey = prefs.getString(_kApiKey) ?? '';
    final endpoint =
        prefs.getString(_kEndpointUrl) ?? ScDataService.defaultLawPhilEndpoint;
    final themeRaw = prefs.getString(_kThemeMode) ?? 'system';
    final seeded = prefs.getBool(_kSeeded) ?? false;

    return AppSettings(
      geminiApiKey: apiKey,
      endpointUrl: endpoint,
      themeMode: _parseThemeMode(themeRaw),
      initialSeedDone: seeded,
    );
  }

  Future<void> saveApiKey(String apiKey) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kApiKey, apiKey.trim());
  }

  Future<void> saveEndpointUrl(String url) async {
    final prefs = await SharedPreferences.getInstance();
    final cleaned = url.trim().isEmpty
        ? ScDataService.defaultLawPhilEndpoint
        : url.trim();
    await prefs.setString(_kEndpointUrl, cleaned);
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kThemeMode, mode.name);
  }

  Future<void> markSeeded(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kSeeded, value);
  }

  ThemeMode _parseThemeMode(String raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }
}
