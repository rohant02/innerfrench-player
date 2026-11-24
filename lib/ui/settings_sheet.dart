import 'package:material_ui/material_ui.dart';

import '../services/download_service.dart';
import '../services/progress_service.dart';
import '../theme/innerfrench_theme.dart';

class SettingsSheet extends StatefulWidget {
  final DownloadService downloadService;
  final ProgressService progressService;

  const SettingsSheet({
    super.key,
    required this.downloadService,
    required this.progressService,
  });

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late TextEditingController _urlController;
  late TextEditingController _modelController;
  late TextEditingController _keyController;

  @override
  void initState() {
    super.initState();
    _urlController =
        TextEditingController(text: widget.progressService.whisperApiUrl);
    _modelController =
        TextEditingController(text: widget.progressService.whisperModel);
    _keyController =
        TextEditingController(text: widget.progressService.whisperApiKey);
  }

  @override
  void dispose() {
    _urlController.dispose();
    _modelController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _saveWhisper() async {
    await widget.progressService.saveWhisperConfig(
      url: _urlController.text,
      apiKey: _keyController.text,
      model: _modelController.text,
    );
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Transcription settings saved.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Container(
      padding: EdgeInsets.fromLTRB(20, 14, 20, bottomInset + 24),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: cs.outline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Settings',
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 20,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 16),

            // Appearance
            ListenableBuilder(
              listenable: widget.progressService,
              builder: (context, _) {
                final isDark =
                    widget.progressService.themeMode == ThemeMode.dark;
                return SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Spotify Midnight Theme',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    isDark
                        ? 'Deep midnight + innerFrench cobalt & mint'
                        : 'Warm innerFrench paper cream + cobalt blue',
                  ),
                  value: isDark,
                  onChanged: (_) => widget.progressService.toggleThemeMode(),
                );
              },
            ),
            const Divider(height: 24),

            // Offline storage
            ListenableBuilder(
              listenable: widget.downloadService,
              builder: (context, _) {
                final count = widget.downloadService.downloadedCount;
                final size = widget.downloadService.formattedStorageUsed;
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(
                    Icons.offline_pin_rounded,
                    color: InnerFrenchColors.mint,
                  ),
                  title: const Text(
                    'Offline Episodes',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text('$count downloaded • $size stored locally'),
                  trailing: count > 0
                      ? TextButton(
                          onPressed: () async {
                            await widget.downloadService.clearAllDownloads();
                          },
                          child: const Text('Clear All'),
                        )
                      : null,
                );
              },
            ),
            const Divider(height: 24),

            // Optional Whisper Auto-Transcription
            Text(
              'Auto-Transcribe (Whisper API / Local GPU)',
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 15,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Optional: connect Groq, OpenAI, or a local faster-whisper server for 1-tap word-level timestamps directly inside the app.',
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  label: const Text('Groq (Fast)'),
                  onPressed: () {
                    _urlController.text =
                        'https://api.groq.com/openai/v1/audio/transcriptions';
                    _modelController.text = 'whisper-large-v3-turbo';
                  },
                ),
                ActionChip(
                  label: const Text('OpenAI'),
                  onPressed: () {
                    _urlController.text =
                        'https://api.openai.com/v1/audio/transcriptions';
                    _modelController.text = 'whisper-1';
                  },
                ),
                ActionChip(
                  label: const Text('Local PC (Emulator)'),
                  onPressed: () {
                    _urlController.text =
                        'http://10.0.2.2:8000/v1/audio/transcriptions';
                    _modelController.text = 'medium';
                  },
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: 'Endpoint URL',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _modelController,
              decoration: InputDecoration(
                labelText: 'Model',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _keyController,
              obscureText: true,
              decoration: InputDecoration(
                labelText: 'API Key (leave blank for local server)',
                filled: true,
                fillColor: cs.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saveWhisper,
                style: FilledButton.styleFrom(
                  backgroundColor: InnerFrenchColors.cobalt,
                  foregroundColor: InnerFrenchColors.cream,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                child: const Text(
                  'Save Transcription Config',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
