import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart';

import 'services/audio_handler.dart';
import 'services/download_service.dart';
import 'services/feed_service.dart';
import 'services/podcast_search_service.dart';
import 'services/progress_service.dart';
import 'services/transcript_service.dart';
import 'services/update_service.dart';
import 'theme/innerfrench_theme.dart';
import 'ui/home_page.dart';

export 'models/episode.dart';
export 'models/transcript.dart';

late PodcastAudioHandler audioHandler;
late DownloadService downloadService;
late ProgressService progressService;
late TranscriptService transcriptService;
late FeedService feedService;
late PodcastSearchService podcastSearchService;
late UpdateService updateService;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  downloadService = DownloadService();
  progressService = ProgressService();
  transcriptService = TranscriptService();
  feedService = FeedService();
  podcastSearchService = PodcastSearchService();
  updateService = UpdateService();

  await Future.wait([
    downloadService.init(),
    progressService.init(),
    transcriptService.init(),
    updateService.init(),
  ]);

  audioHandler = await AudioService.init(
    builder: () => PodcastAudioHandler(
      downloads: downloadService,
      progress: progressService,
    ),
    config: const AudioServiceConfig(
      androidNotificationChannelId: 'com.example.innerfrench.audio',
      androidNotificationChannelName: 'innerFrench Playback',
      androidNotificationChannelDescription:
          'Media controls for innerFrench podcast episodes',
      androidNotificationIcon: 'drawable/ic_stat_innerfrench',
      notificationColor: InnerFrenchColors.cobalt,
      androidNotificationOngoing: true,
      androidStopForegroundOnPause: true,
      fastForwardInterval: Duration(seconds: 10),
      rewindInterval: Duration(seconds: 5),
    ),
  );

  runApp(const InnerFrenchApp());
}

class InnerFrenchApp extends StatelessWidget {
  const InnerFrenchApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: progressService,
      builder: (context, _) {
        return MaterialApp(
          title: 'innerFrench',
          debugShowCheckedModeBanner: false,
          theme: InnerFrenchTheme.light,
          darkTheme: InnerFrenchTheme.dark,
          themeMode: progressService.themeMode,
          home: HomePage(
            audioHandler: audioHandler,
            feedService: feedService,
            downloadService: downloadService,
            progressService: progressService,
            transcriptService: transcriptService,
            podcastSearchService: podcastSearchService,
            updateService: updateService,
          ),
        );
      },
    );
  }
}
