/// Application configuration screen for BYOK AI credentials, public legal data
/// endpoints, Material 3 theme selection, and local cache maintenance.
///
/// Responsibility: Synchronizes editable form controllers with async
/// [settingsProvider] values, guards destructive SQLite cache clears behind an
/// explicit confirmation dialog, and provides clear Snackbar feedback.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_providers.dart';
import '../services/gemini_legal_service.dart';
import '../services/sc_data_service.dart';

/// Configuration view for Gemini BYOK credentials, jurisprudence endpoints,
/// appearance mode, and local SQLite archive management.
///
/// Keeps persistence concerns delegated to [settingsProvider] and
/// [caseLibraryProvider] while managing form lifecycle cleanly in widget state.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _apiKeyController = TextEditingController();
  final TextEditingController _modelController = TextEditingController();
  final TextEditingController _endpointController = TextEditingController();
  bool _obscureApiKey = true;
  bool _initializedControllers = false;

  @override
  void dispose() {
    _apiKeyController.dispose();
    _modelController.dispose();
    _endpointController.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _confirmClearCache() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('Clear Offline Cache?'),
          content: const Text(
            'This removes all locally cached Supreme Court decisions, FTS5 indexes, and saved AI digests from SQLite.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Clear Cache'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      await ref.read(caseLibraryProvider.notifier).clearLocalCache();
      _showMessage('Local SQLite jurisprudence cache cleared.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final settingsAsync = ref.watch(settingsProvider);
    final libraryState = ref.watch(caseLibraryProvider);
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    final settings = settingsAsync.value;
    if (settings != null && !_initializedControllers) {
      _apiKeyController.text = settings.geminiApiKey;
      _modelController.text = settings.geminiModel;
      _endpointController.text = settings.endpointUrl;
      _initializedControllers = true;
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Settings & BYOK',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      body: settingsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Failed to load settings: $err')),
        data: (current) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.auto_awesome, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Google Gemini API Key (BYOK)',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: current.hasApiKey
                                ? colorScheme.primaryContainer
                                : colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            current.geminiModel,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Enter your Google AI Studio API key. Stored locally on this device to power Case Digests, ALAC Bar Q&A, and Socratic Recitation on ${current.geminiModel}.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _apiKeyController,
                      obscureText: _obscureApiKey,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: InputDecoration(
                        labelText: 'Gemini API Key',
                        hintText: 'AIzaSy…',
                        prefixIcon: const Icon(Icons.vpn_key_outlined),
                        suffixIcon: IconButton(
                          onPressed: () =>
                              setState(() => _obscureApiKey = !_obscureApiKey),
                          icon: Icon(
                            _obscureApiKey
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _modelController,
                      autocorrect: false,
                      enableSuggestions: false,
                      decoration: const InputDecoration(
                        labelText: 'Gemini Model ID',
                        hintText: GeminiLegalService.modelName,
                        prefixIcon: Icon(Icons.memory_outlined),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: GeminiLegalService.recommendedModels.map((m) {
                        return ChoiceChip(
                          label: Text(m),
                          selected: current.geminiModel == m,
                          onSelected: (_) async {
                            _modelController.text = m;
                            await ref
                                .read(settingsProvider.notifier)
                                .updateGeminiModel(m);
                            _showMessage('Switched Gemini model to $m.');
                          },
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        FilledButton.icon(
                          onPressed: () async {
                            await ref
                                .read(settingsProvider.notifier)
                                .updateApiKey(_apiKeyController.text);
                            await ref
                                .read(settingsProvider.notifier)
                                .updateGeminiModel(_modelController.text);
                            _showMessage('Gemini API key and model saved locally.');
                          },
                          icon: const Icon(Icons.save_outlined, size: 18),
                          label: const Text('Save AI Config'),
                        ),
                        const SizedBox(width: 10),
                        if (current.hasApiKey)
                          TextButton(
                            onPressed: () async {
                              _apiKeyController.clear();
                              await ref
                                  .read(settingsProvider.notifier)
                                  .updateApiKey('');
                              _showMessage('Gemini API key cleared.');
                            },
                            child: const Text('Remove'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.public, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Public Jurisprudence Endpoint',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Supports LawPhil / SC E-Library HTML decision pages, RSS feeds, or custom JSON jurisprudence APIs.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _endpointController,
                      keyboardType: TextInputType.url,
                      decoration: const InputDecoration(
                        labelText: 'Repository / API Endpoint URL',
                        prefixIcon: Icon(Icons.link),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ActionChip(
                          label: const Text('LawPhil'),
                          onPressed: () {
                            _endpointController.text =
                                ScDataService.defaultLawPhilEndpoint;
                          },
                        ),
                        ActionChip(
                          label: const Text('SC E-Library'),
                          onPressed: () {
                            _endpointController.text =
                                ScDataService.defaultScElibraryEndpoint;
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await ref
                            .read(settingsProvider.notifier)
                            .updateEndpointUrl(_endpointController.text);
                        _showMessage('Jurisprudence endpoint updated.');
                      },
                      icon: const Icon(Icons.check, size: 18),
                      label: const Text('Save Endpoint'),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.palette_outlined, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Text(
                          'Appearance',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<ThemeMode>(
                        segments: const [
                          ButtonSegment(
                            value: ThemeMode.system,
                            icon: Icon(Icons.brightness_auto),
                            label: Text('System'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.light,
                            icon: Icon(Icons.light_mode_outlined),
                            label: Text('Light'),
                          ),
                          ButtonSegment(
                            value: ThemeMode.dark,
                            icon: Icon(Icons.dark_mode_outlined),
                            label: Text('Dark'),
                          ),
                        ],
                        selected: {current.themeMode},
                        onSelectionChanged: (selected) {
                          ref
                              .read(settingsProvider.notifier)
                              .updateThemeMode(selected.first);
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.storage_outlined, color: colorScheme.primary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Local SQLite FTS5 Archive',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Text(
                          '${libraryState.totalCachedCount} cases',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Restore the built-in landmark Philippine Supreme Court decisions (Oposa, Tan-Andal, Molina, Genosa, Valenzuela, Tijam, Belgica, Marti, Malabanan, Escritor, and more) into your offline index.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: libraryState.isSyncing
                              ? null
                              : () async {
                                  final count = await ref
                                      .read(caseLibraryProvider.notifier)
                                      .syncLandmarkPack();
                                  _showMessage(
                                    'Synced $count landmark Supreme Court decisions into SQLite.',
                                  );
                                },
                          icon: const Icon(Icons.download_done, size: 18),
                          label: const Text('Sync Landmark Cases'),
                        ),
                        OutlinedButton.icon(
                          onPressed: libraryState.totalCachedCount == 0
                              ? null
                              : _confirmClearCache,
                          icon: const Icon(Icons.delete_outline, size: 18),
                          label: const Text('Clear Cache'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
