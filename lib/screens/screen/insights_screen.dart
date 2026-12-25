import 'package:flutter/material.dart';
import 'package:Bloomee/services/db/db_provider.dart';
import 'package:Bloomee/services/db/dao/history_dao.dart';
import 'package:Bloomee/services/db/dao/track_dao.dart';
import 'package:Bloomee/services/db/listening_event.dart';
import 'package:isar_community/isar.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  late Future<_InsightsData> _insights;

  String _selectedPeriod = 'All Time';

  @override
  void initState() {
    super.initState();
    _insights = loadInsights();
  }

  // Get the best available artwork URL.
  String? getArtwork(dynamic artwork) {
    if (artwork == null) return null;

    final url = artwork.urlHigh ?? artwork.url ?? artwork.urlLow;

    if (url == null || url.toString().trim().isEmpty) {
      return null;
    }

    return url.toString();
  }

  // Load listening history and apply selected period.
  Future<_InsightsData> loadInsights({
    String period = 'All Time',
  }) async {
    final trackDao = TrackDAO(DBProvider.db);
    final historyDao = HistoryDAO(DBProvider.db, trackDao);

    final history = await historyDao.getRawHistory(limit: 0);

    final now = DateTime.now();

    final filteredHistory = history.where((entry) {
      final playedAt = entry.playedAt;

      switch (period) {
        case 'This Month':
          return playedAt.year == now.year && playedAt.month == now.month;

        case 'This Year':
          return playedAt.year == now.year;

        default:
          return true;
      }
    }).toList();

    final Map<String, _SongStats> songs = {};
    final Map<String, _ArtistStats> artists = {};

    int totalPlays = 0;

    for (final entry in filteredHistory) {
      final track = entry.track.value;

      if (track == null) continue;

      totalPlays++;

      final id = track.mediaId;
      final songImage = getArtwork(track.thumbnail);

      // Count song plays.
      if (songs.containsKey(id)) {
        songs[id]!.plays++;
        songs[id]!.thumbnailUrl ??= songImage;
      } else {
        songs[id] = _SongStats(
          title: track.title,
          artist: track.artists
                  ?.map((a) => a.name)
                  .whereType<String>()
                  .join(', ') ??
              'Unknown Artist',
          thumbnailUrl: songImage,
          plays: 1,
        );
      }

      // Count each artist once per play.
      final playedArtists = <String>{};

      for (final artist in track.artists ?? []) {
        final name = artist.name;

        if (name == null || name.trim().isEmpty) {
          continue;
        }

        final cleanName = name.trim();
        final key = cleanName.toLowerCase();

        if (!playedArtists.add(key)) continue;

        final artistImage = getArtwork(artist.thumbnail);

        if (artists.containsKey(key)) {
          artists[key]!.plays++;
          artists[key]!.thumbnailUrl ??= artistImage;
        } else {
          artists[key] = _ArtistStats(
            name: cleanName,
            thumbnailUrl: artistImage,
            plays: 1,
          );
        }
      }
    }

    // Sort songs by play count.
    final topSongs = songs.values.toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));

    // Sort artists by play count.
    final topArtists = artists.values.toList()
      ..sort((a, b) => b.plays.compareTo(a.plays));

    // Measured listening time for the same period.
    final isar = await DBProvider.db;
    final events = await isar.listeningEventDBs.where().findAll();
    final listenedMs = events.where((e) {
      if (period == 'All Time') return true;
      if (e.startedAt.year != now.year) return false;
      return period == 'This Year' || e.startedAt.month == now.month;
    }).fold<int>(0, (sum, e) => sum + e.listenedMs);

    return _InsightsData(
      listened: Duration(milliseconds: listenedMs),
      songs: topSongs.take(10).toList(),
      artists: topArtists.take(10).toList(),
      totalPlays: totalPlays,
      uniqueSongs: songs.length,
      uniqueArtists: artists.length,
    );
  }

  // Song and artist artwork with fallback icons.
  Widget artwork(String? url, {bool circular = false}) {
    final fallback = Container(
      color: Colors.grey.shade800,
      alignment: Alignment.center,
      child: Icon(
        circular ? Icons.person : Icons.music_note,
        color: Colors.white70,
        size: 30,
      ),
    );

    Widget image;

    if (url == null || url.isEmpty) {
      image = fallback;
    } else {
      image = Image.network(
        url,
        fit: BoxFit.cover,
        width: 58,
        height: 58,
        errorBuilder: (context, error, stackTrace) {
          return fallback;
        },
        loadingBuilder: (context, child, progress) {
          if (progress == null) return child;

          return Container(
            color: Colors.grey.shade800,
            alignment: Alignment.center,
            child: const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
              ),
            ),
          );
        },
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(circular ? 50 : 10),
      child: SizedBox(
        width: 58,
        height: 58,
        child: image,
      ),
    );
  }

  // Section headings.
  Widget sectionTitle(String label, String title) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(
            fontSize: 12,
            letterSpacing: 2,
            fontWeight: FontWeight.bold,
            color: Colors.pinkAccent,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          title,
          style: const TextStyle(
            fontSize: 23,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  // Statistics card.
  Widget statCard(String title, String value, IconData icon) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              icon,
              color: Colors.pinkAccent,
              size: 30,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    value,
                    style: const TextStyle(
                      fontSize: 25,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Colors.grey.shade500,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Song ranking list.
  Widget songList(_InsightsData data) {
    if (data.songs.isEmpty) {
      return const Text(
        'No songs played during this period.',
      );
    }

    return Column(
      children: List.generate(data.songs.length, (index) {
        final song = data.songs[index];

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 5,
            ),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 25,
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                    ),
                  ),
                ),
                artwork(song.thumbnailUrl),
              ],
            ),
            title: Text(
              song.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              song.artist,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              '${song.plays} plays',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.pinkAccent,
              ),
            ),
          ),
        );
      }),
    );
  }

  // Artist ranking list.
  Widget artistList(_InsightsData data) {
    if (data.artists.isEmpty) {
      return const Text(
        'No artist information available during this period.',
      );
    }

    return Column(
      children: List.generate(data.artists.length, (index) {
        final artist = data.artists[index];

        return Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: ListTile(
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 5,
            ),
            leading: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: 25,
                  child: Text(
                    '${index + 1}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 17,
                    ),
                  ),
                ),
                artwork(
                  artist.thumbnailUrl,
                  circular: true,
                ),
              ],
            ),
            title: Text(
              artist.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            trailing: Text(
              '${artist.plays} plays',
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Colors.pinkAccent,
              ),
            ),
          ),
        );
      }),
    );
  }

  // Listening period dropdown.
  Widget periodFilter() {
    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: 190,
        child: DropdownButtonFormField<String>(
          value: _selectedPeriod,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Listening Period',
            border: OutlineInputBorder(),
            contentPadding: EdgeInsets.symmetric(
              horizontal: 12,
              vertical: 8,
            ),
          ),
          items: const [
            DropdownMenuItem(
              value: 'All Time',
              child: Text('All Time'),
            ),
            DropdownMenuItem(
              value: 'This Month',
              child: Text('This Month'),
            ),
            DropdownMenuItem(
              value: 'This Year',
              child: Text('This Year'),
            ),
          ],
          onChanged: (value) {
            if (value == null) return;

            setState(() {
              _selectedPeriod = value;
              _insights = loadInsights(period: value);
            });
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Bloomee Insights'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh insights',
            onPressed: () {
              setState(() {
                _insights = loadInsights(
                  period: _selectedPeriod,
                );
              });
            },
          ),
        ],
      ),
      body: FutureBuilder<_InsightsData>(
        future: _insights,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(),
            );
          }

          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Unable to load insights:\n${snapshot.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: Text('No insights available.'),
            );
          }

          final data = snapshot.data!;

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: 1050,
              ),
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  // Listening overview.
                  sectionTitle(
                    'YOUR ACTIVITY',
                    'Listening Overview',
                  ),

                  const SizedBox(height: 16),

                  // Period filter.
                  periodFilter(),

                  const SizedBox(height: 18),

                  // Responsive statistics cards.
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final columns = constraints.maxWidth >= 900
                          ? 4
                          : constraints.maxWidth >= 420
                              ? 2
                              : 1;

                      return GridView.count(
                        crossAxisCount: columns,
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        crossAxisSpacing: 14,
                        mainAxisSpacing: 14,
                        childAspectRatio: 2.6,
                        children: [
                          statCard(
                            'Total Plays',
                            '${data.totalPlays}',
                            Icons.play_circle_fill,
                          ),
                          statCard(
                            'Unique Songs',
                            '${data.uniqueSongs}',
                            Icons.music_note,
                          ),
                          statCard(
                            'Unique Artists',
                            '${data.uniqueArtists}',
                            Icons.mic,
                          ),
                          statCard(
                            'Listening Time',
                            '${data.listened.inHours}h '
                                '${data.listened.inMinutes % 60}m',
                            Icons.timer,
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 32),

                  // Top songs.
                  sectionTitle(
                    'YOUR MUSIC',
                    'Top 10 Most Played Songs',
                  ),

                  const SizedBox(height: 16),

                  songList(data),

                  const SizedBox(height: 28),

                  // Top artists.
                  sectionTitle(
                    'YOUR FAVOURITES',
                    'Top 10 Artists',
                  ),

                  const SizedBox(height: 16),

                  artistList(data),

                  const SizedBox(height: 30),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// Song statistics.
class _SongStats {
  final String title;
  final String artist;
  String? thumbnailUrl;
  int plays;

  _SongStats({
    required this.title,
    required this.artist,
    required this.thumbnailUrl,
    required this.plays,
  });
}

// Artist statistics.
class _ArtistStats {
  final String name;
  String? thumbnailUrl;
  int plays;

  _ArtistStats({
    required this.name,
    required this.thumbnailUrl,
    required this.plays,
  });
}

// Complete Insights data.
class _InsightsData {
  final List<_SongStats> songs;
  final List<_ArtistStats> artists;

  final int totalPlays;
  final int uniqueSongs;
  final int uniqueArtists;
  final Duration listened;

  _InsightsData({
    required this.songs,
    required this.artists,
    required this.totalPlays,
    required this.uniqueSongs,
    required this.uniqueArtists,
    required this.listened,
  });
}
