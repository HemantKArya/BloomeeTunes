import 'package:isar_community/isar.dart';

part 'listening_event.g.dart';

/// One stretch of listening to one track. Kept apart from playback history,
/// so the automatic history cleanup does not delete it.
@collection
class ListeningEventDB {
  Id id = Isar.autoIncrement;

  @Index()
  late DateTime startedAt;

  late String mediaId;
  late String title;
  List<String> artists = [];
  int listenedMs = 0;
}
