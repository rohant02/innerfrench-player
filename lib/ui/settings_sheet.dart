import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../services/dictionary_service.dart';
import '../services/download_service.dart';
import '../services/progress_service.dart';
import '../services/transcript_service.dart';
import '../services/update_service.dart';
import '../theme/innerfrench_theme.dart';

class SettingsSheet extends StatefulWidget {
  final DownloadService downloadService;
  final ProgressService progressService;
  final TranscriptService transcriptService;
  final UpdateService? updateService;
  final DictionaryService? dictionaryService;

  const SettingsSheet({
    super.key,
    required this.downloadService,
    required this.progressService,
    required this.transcriptService,
    this.updateService,
    this.dictionaryService,
  });

  @override
  State<SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<SettingsSheet> {
  late TextEditingController _urlController;
  late TextEditingController _modelController;
  late TextEditingController _keyController;

  bool _testingConnection = false;
  bool _savedNotice = false;
  WhisperConnectionResult? _testResult;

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
      setState(() => _savedNotice = true);
    }
  }

  Future<void> _testConnection() async {
    setState(() {
      _testingConnection = true;
      _savedNotice = false;
      _testResult = null;
    });
    await widget.progressService.saveWhisperConfig(
      url: _urlController.text,
      apiKey: _keyController.text,
      model: _modelController.text,
    );
    final result = await widget.transcriptService.testWhisperEndpoint(
      url: _urlController.text,
      apiKey: _keyController.text,
      model: _modelController.text,
    );
    if (mounted) {
      setState(() {
        _testingConnection = false;
        _testResult = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final media = MediaQuery.of(context);
    final bottomSpace =
        math.max(media.viewInsets.bottom, media.viewPadding.bottom);

    return Container(
      constraints: BoxConstraints(maxHeight: media.size.height * 0.92),
      padding: EdgeInsets.fromLTRB(20, 14, 20, bottomSpace + 24),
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
            const SizedBox(height: 6),
            ListenableBuilder(
              listenable: Listenable.merge([
                widget.progressService,
                widget.transcriptService,
              ]),
              builder: (context, _) {
                final enabled = widget.progressService.autoTranscribeDownloads;
                final queueCount = widget.transcriptService.backgroundQueueCount;
                return SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text(
                    'Auto-transcribe downloaded episodes',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                  ),
                  subtitle: Text(
                    queueCount > 0
                        ? 'Running in background ($queueCount queued)...'
                        : 'Automatically generate Whisper timestamps when you download an episode',
                    style: const TextStyle(fontSize: 12),
                  ),
                  value: enabled,
                  onChanged: (val) =>
                      widget.progressService.setAutoTranscribeDownloads(val),
                );
              },
            ),
            const SizedBox(height: 6),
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
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _testingConnection ? null : _testConnection,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    icon: _testingConnection
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering_rounded, size: 18),
                    label: Text(
                      _testingConnection ? 'Testing...' : 'Test Key',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _saveWhisper,
                    style: FilledButton.styleFrom(
                      backgroundColor: InnerFrenchColors.cobalt,
                      foregroundColor: InnerFrenchColors.cream,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                    child: const Text(
                      'Save Config',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                ),
              ],
            ),
            if (_savedNotice) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: BoxDecoration(
                  color: InnerFrenchColors.mint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: InnerFrenchColors.mint.withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.check_circle_rounded,
                      size: 16,
                      color: InnerFrenchColors.mint,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Transcription settings saved.',
                      style: TextStyle(
                        color: cs.onSurface,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (_testResult != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: (_testResult!.ok
                          ? InnerFrenchColors.mint
                          : InnerFrenchColors.rose)
                      .withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: (_testResult!.ok
                            ? InnerFrenchColors.mint
                            : InnerFrenchColors.rose)
                        .withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          _testResult!.ok
                              ? Icons.verified_rounded
                              : Icons.error_outline_rounded,
                          size: 17,
                          color: _testResult!.ok
                              ? InnerFrenchColors.mint
                              : InnerFrenchColors.rose,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _testResult!.title,
                            style: TextStyle(
                              color: cs.onSurface,
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _testResult!.details,
                      style: TextStyle(
                        color: cs.onSurfaceVariant,
                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (widget.dictionaryService != null) ...[
              const Divider(height: 28),
              _OfflineDictionarySection(
                dictionaryService: widget.dictionaryService!,
              ),
            ],
            if (widget.updateService != null) ...[
              const Divider(height: 28),
              _AppUpdatesSection(updateService: widget.updateService!),
            ],
          ],
        ),
      ),
    );
  }
}

class _OfflineDictionarySection extends StatelessWidget {
  final DictionaryService dictionaryService;

  const _OfflineDictionarySection({required this.dictionaryService});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: dictionaryService,
      builder: (context, _) {
        final ready = dictionaryService.isDownloaded;
        final downloading = dictionaryService.isDownloading;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Offline French Dictionary & Conjugator',
                        style: TextStyle(
                          color: cs.onSurface,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        ready
                            ? '${dictionaryService.entryCount} words • ${dictionaryService.verbCount} verbs (${dictionaryService.formattedSize})'
                            : '122k words + 7,000+ verb conjugations (~13 MB download)',
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                if (ready && !downloading)
                  TextButton(
                    onPressed: dictionaryService.deleteDictionary,
                    child: const Text('Remove'),
                  )
                else if (downloading)
                  TextButton(
                    onPressed: dictionaryService.cancelDownload,
                    child: const Text('Cancel'),
                  )
                else
                  FilledButton.tonalIcon(
                    onPressed: dictionaryService.downloadDictionary,
                    icon: const Icon(Icons.download_rounded, size: 17),
                    label: const Text(
                      'Download',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
            if (downloading) ...[
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: dictionaryService.downloadProgress > 0
                    ? dictionaryService.downloadProgress
                    : null,
                color: InnerFrenchColors.mint,
              ),
            ],
            if (dictionaryService.statusMessage != null) ...[
              const SizedBox(height: 6),
              Text(
                dictionaryService.statusMessage!,
                style: TextStyle(
                  color: ready ? InnerFrenchColors.mint : cs.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _AppUpdatesSection extends StatelessWidget {
  final UpdateService updateService;

  const _AppUpdatesSection({required this.updateService});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: updateService,
      builder: (context, _) {
        final status = updateService.status;
        final release = updateService.availableRelease;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'App Updates',
                        style: TextStyle(
                          color: cs.onSurface,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Installed: v${updateService.currentVersion} (build ${updateService.currentBuildNumber})',
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: status == UpdateStatus.checking ||
                          status == UpdateStatus.downloading
                      ? null
                      : () => updateService.checkForUpdate(),
                  icon: status == UpdateStatus.checking
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.system_update_rounded, size: 17),
                  label: Text(
                    status == UpdateStatus.checking ? 'Checking...' : 'Check',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            if (updateService.statusMessage != null) ...[
              const SizedBox(height: 8),
              Text(
                updateService.statusMessage!,
                style: TextStyle(
                  color: status == UpdateStatus.error
                      ? cs.error
                      : InnerFrenchColors.mint,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (release != null) ...[
              const SizedBox(height: 10),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: InnerFrenchColors.mint.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${release.title} (${release.sizeLabel})',
                      style: TextStyle(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w800,
                        fontSize: 13.5,
                      ),
                    ),
                    if (release.releaseNotes.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        release.releaseNotes,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    if (status == UpdateStatus.downloading) ...[
                      LinearProgressIndicator(
                        value: updateService.downloadProgress > 0
                            ? updateService.downloadProgress
                            : null,
                        color: InnerFrenchColors.mint,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${(updateService.downloadProgress * 100).round()}% downloaded',
                        style: TextStyle(
                          color: cs.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ] else
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: updateService.downloadAndInstall,
                          style: FilledButton.styleFrom(
                            backgroundColor: InnerFrenchColors.mint,
                            foregroundColor: InnerFrenchColors.midnight,
                          ),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: Text(
                            status == UpdateStatus.needsPermission ||
                                    status == UpdateStatus.readyToInstall
                                ? 'Install Update'
                                : 'Download & Install v${release.version}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}
