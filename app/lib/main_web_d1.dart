import 'main_web_demo.dart' show runWebShell;
import 'providers/d1_fogs_provider.dart';
import 'providers/d1_drops_provider.dart';
import 'repositories/d1_fog_repository.dart';
import 'repositories/d1_drop_repository.dart';
import 'repositories/weather_repository.dart';
import 'repositories/drop_activity_repository.dart';
import 'repositories/ingest_repository.dart';
import 'repositories/article_preview_repository.dart';

Future<void> main() => runWebShell(
  (_) => D1Fogs(repository: D1FogRepository(), indexReferences: true),
  drops: (_) => D1Drops(repository: D1DropRepository()),
  dailyFogs: D1FogRepository.new,
  backupAvailable: true,
  weather: WeatherRepository.new,
  dropActivity: DropActivityRepository.new,
  ingest: IngestRepository.new,
  articlePreview: ArticlePreviewRepository.new,
);
