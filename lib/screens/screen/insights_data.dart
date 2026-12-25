import 'package:Bloomee/services/db/global_db.dart';

/// Statistics for one selected period. The dashboard and both See More
/// pages read the same object, so their numbers always agree.
class InsightsData {
  InsightsData._({
    required this.periodLabel,
    required this.songs,
    required this.artists,
    required this.totalPlays,
    required this.listened,
  });

  final String periodLabel;

  /// Every song and artist in the period, ranked by play count.
  final List<SongStats> songs;
  final List<ArtistStats> artists;
  final int totalPlays;
  final Duration listened;

  int get uniqueSongs => songs.length;
  int get uniqueArtists => artists.length;

  /// [history] must already be filtered to the period, with tracks loaded.
  factory InsightsData.fromHistory(
    Iterable<PlaybackHistoryDB> history, {
    required String periodLabel,
    required Duration listened,
  }) {
    final songs = <String, SongStats>{};
    final artists = <String, ArtistStats>{};
    var totalPlays = 0;

    for (final entry in history) {
      final track = entry.track.value;
      if (track == null) continue;

      totalPlays++;

      final song = songs.putIfAbsent(track.mediaId, () {
        final names =
            track.artists?.map((a) => a.name).whereType<String>().join(', ') ??
                '';
        return SongStats(
          title: track.title,
          artist: names.isEmpty ? 'Unknown Artist' : names,
        );
      });
      song.plays++;
      song.imageUrl ??= _artworkUrl(track.thumbnail);

      // Count each artist once per play.
      final counted = <String>{};
      for (final artist in track.artists ?? []) {
        final String name = (artist.name ?? '').trim();
        if (name.isEmpty || !counted.add(name.toLowerCase())) continue;

        final stats = artists.putIfAbsent(
          name.toLowerCase(),
          () => ArtistStats(name: name),
        );
        stats.plays++;
        stats.imageUrl ??= _artworkUrl(artist.thumbnail);
      }
    }

    return InsightsData._(
      periodLabel: periodLabel,
      songs: _ranked(songs.values, (s) => s.title),
      artists: _ranked(artists.values, (a) => a.name),
      totalPlays: totalPlays,
      listened: listened,
    );
  }

  // Sort by plays (then name, so ties stay in place) and number the ranks.
  static List<T> _ranked<T extends RankedStats>(
    Iterable<T> items,
    String Function(T) name,
  ) {
    final list = items.toList()
      ..sort((a, b) {
        final byPlays = b.plays.compareTo(a.plays);
        return byPlays != 0 ? byPlays : name(a).compareTo(name(b));
      });
    for (var i = 0; i < list.length; i++) {
      list[i].rank = i + 1;
    }
    return list;
  }

  // Get the best available artwork URL.
  static String? _artworkUrl(dynamic artwork) {
    if (artwork == null) return null;
    final url = artwork.urlHigh ?? artwork.url ?? artwork.urlLow;
    if (url == null || url.toString().trim().isEmpty) return null;
    return url.toString();
  }
}

abstract class RankedStats {
  int rank = 0;
  int plays = 0;
  String? imageUrl;
}

class SongStats extends RankedStats {
  SongStats({required this.title, required this.artist});

  final String title;
  final String artist;
}

class ArtistStats extends RankedStats {
  ArtistStats({required this.name});

  final String name;
}

String playsLabel(int plays) => plays == 1 ? '1 play' : '$plays plays';
