import 'package:flutter/material.dart';
import 'package:Bloomee/services/db/db_provider.dart';
import 'package:Bloomee/services/db/dao/history_dao.dart';
import 'package:Bloomee/services/db/dao/track_dao.dart';
import 'package:Bloomee/services/db/listening_event.dart';
import 'package:Bloomee/screens/screen/insights_artists_screen.dart';
import 'package:Bloomee/screens/screen/insights_data.dart';
import 'package:Bloomee/screens/screen/insights_songs_screen.dart';
import 'package:Bloomee/screens/screen/insights_widgets.dart';
import 'package:isar_community/isar.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  late Future<InsightsData> _insights;

  String _selectedPeriod = 'All Time';
  DateTime? _specificDate;
  DateTimeRange? _range;
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  // Local midnight at the start of a timestamp's day.
  DateTime dayOf(DateTime time) {
    final local = time.toLocal();
    return DateTime(local.year, local.month, local.day);
  }

  // Whether a timestamp falls inside the selected period.
  bool inPeriod(DateTime time, String period) {
    final day = dayOf(time);
    final today = dayOf(DateTime.now());

    switch (period) {
      case 'Today':
        return day == today;
      case 'This Month':
        return day.year == today.year && day.month == today.month;
      case 'This Year':
        return day.year == today.year;
      case 'Specific Date':
        return day == _specificDate;
      case 'Custom Date Range':
        final range = _range;
        return range != null &&
            !day.isBefore(dayOf(range.start)) &&
            !day.isAfter(dayOf(range.end));
      default:
        return true;
    }
  }

  void reload() {
    setState(() {
      _insights = loadInsights(period: _selectedPeriod);
    });
  }

  // Every day that has a recorded play or measured listening time.
  Future<List<DateTime>> daysWithData() async {
    final historyDao = HistoryDAO(DBProvider.db, TrackDAO(DBProvider.db));
    final history = await historyDao.getRawHistory(limit: 0);
    final isar = await DBProvider.db;
    final events = await isar.listeningEventDBs.where().findAll();

    return <DateTime>{
      for (final entry in history) dayOf(entry.playedAt),
      for (final event in events) dayOf(event.startedAt),
    }.toList()
      ..sort();
  }

  // Handle a dropdown choice. Cancelling a calendar keeps the old filter.
  Future<void> choosePeriod(String period) async {
    if (period == 'Specific Date' || period == 'Custom Date Range') {
      final days = await daysWithData();
      if (!mounted) return;

      if (days.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No listening history yet.')),
        );
        return;
      }

      final today = dayOf(DateTime.now());
      final first = days.first;
      final last = days.last.isAfter(today) ? days.last : today;

      if (period == 'Specific Date') {
        final available = days.toSet();
        final picked = await showDatePicker(
          context: context,
          firstDate: first,
          lastDate: last,
          initialDate:
              available.contains(_specificDate) ? _specificDate : days.last,
          selectableDayPredicate: (day) => available.contains(dayOf(day)),
          helpText: 'Select a listening date',
          confirmText: 'Apply',
          cancelText: 'Cancel',
        );
        if (picked == null || !mounted) return;
        _specificDate = dayOf(picked);
      } else {
        final previous = _range;
        final picked = await showDateRangePicker(
          context: context,
          firstDate: first,
          lastDate: last,
          initialDateRange: previous != null &&
                  !previous.start.isBefore(first) &&
                  !previous.end.isAfter(last)
              ? previous
              : null,
          helpText: 'Select start and end dates',
          saveText: 'Apply',
          confirmText: 'Apply',
          cancelText: 'Cancel',
          errorInvalidRangeText: 'End date cannot be before start date.',
          builder: (context, child) => Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460, maxHeight: 620),
              child: child,
            ),
          ),
        );
        if (picked == null || !mounted) return;
        _range = picked;
      }
    }

    _selectedPeriod = period;
    reload();
  }

  // The selected date or range, in words.
  String? selectionLabel() {
    if (_selectedPeriod == 'Specific Date' && _specificDate != null) {
      final date = _specificDate!;
      final format = MaterialLocalizations.of(context).formatMediumDate;
      return '${format(date)}, ${date.year}';
    }

    if (_selectedPeriod == 'Custom Date Range' && _range != null) {
      final range = _range!;
      final format = MaterialLocalizations.of(context).formatMediumDate;
      return '${format(range.start)}, ${range.start.year} to '
          '${format(range.end)}, ${range.end.year}';
    }

    return null;
  }

  @override
  void initState() {
    super.initState();
    _insights = loadInsights();
  }

  // Load listening history and apply selected period.
  Future<InsightsData> loadInsights({String period = 'All Time'}) async {
    // Read before any await, so the label matches this request.
    final periodLabel = selectionLabel() ?? period;
    final trackDao = TrackDAO(DBProvider.db);
    final historyDao = HistoryDAO(DBProvider.db, trackDao);

    final history = await historyDao.getRawHistory(limit: 0);

    final filteredHistory =
        history.where((entry) => inPeriod(entry.playedAt, period)).toList();

    // Measured listening time for the same period.
    final isar = await DBProvider.db;
    final events = await isar.listeningEventDBs.where().findAll();
    final listenedMs = events
        .where((e) => inPeriod(e.startedAt, period))
        .fold<int>(0, (sum, e) => sum + e.listenedMs);

    return InsightsData.fromHistory(
      filteredHistory,
      periodLabel: periodLabel,
      listened: Duration(milliseconds: listenedMs),
    );
  }

  // Section heading with an optional See More button.
  Widget sectionTitle(String title, {VoidCallback? onSeeMore}) {
    return Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
          ),
        ),
        if (onSeeMore != null)
          TextButton(
            onPressed: onSeeMore,
            style: TextButton.styleFrom(foregroundColor: insightsPink),
            child: const Text('See More'),
          ),
      ],
    );
  }

  // Statistics card with an animated number.
  Widget statCard(
    String title,
    int value,
    IconData icon, [
    String Function(int)? format,
  ]) {
    return Card(
      color: insightsSurface,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Icon(icon, color: insightsPink, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CountUp(value: value, format: format ?? (v) => '$v'),
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Up to three cards, side by side when there is room.
  Widget topThree(List<Widget> cards, String emptyText) {
    if (cards.isEmpty) return Text(emptyText);

    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 640 ? 3 : 1;
        final width = ((constraints.maxWidth - 12 * (columns - 1)) / columns)
            .floorToDouble();

        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (var i = 0; i < cards.length; i++)
              SizedBox(
                width: width,
                child: Entrance(delayMs: i * 90, child: cards[i]),
              ),
          ],
        );
      },
    );
  }

  // Cross-fade when a new filter or refresh delivers new data.
  Widget fadeOnChange(InsightsData data, Widget child) {
    return AnimatedSwitcher(
      duration: MediaQuery.of(context).disableAnimations
          ? Duration.zero
          : const Duration(milliseconds: 300),
      child: KeyedSubtree(key: ObjectKey(data), child: child),
    );
  }

  void openPage(Widget page) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  // Listening period dropdown.
  Widget periodFilter() {
    final label = selectionLabel();

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 8,
      children: [
        if (label != null)
          ActionChip(
            avatar: const Icon(
              Icons.calendar_month,
              size: 18,
              color: Colors.pinkAccent,
            ),
            label: Text(label),
            tooltip: 'Change date',
            onPressed: () => choosePeriod(_selectedPeriod),
          )
        else
          const SizedBox.shrink(),
        SizedBox(
          width: 220,
          child: InputDecorator(
            decoration: const InputDecoration(
              labelText: 'Listening Period',
              border: OutlineInputBorder(),
              contentPadding: EdgeInsets.symmetric(horizontal: 12),
            ),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                value: _selectedPeriod,
                isExpanded: true,
                items: [
                  for (final period in const [
                    'All Time',
                    'Today',
                    'This Month',
                    'This Year',
                    'Specific Date',
                    'Custom Date Range',
                  ])
                    DropdownMenuItem(value: period, child: Text(period)),
                ],
                onChanged: (value) {
                  if (value != null) choosePeriod(value);
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: insightsBackground,
      appBar: AppBar(
        backgroundColor: insightsBackground,
        title: const Text('Bloomee Insights'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh insights',
            onPressed: reload,
          ),
        ],
      ),
      body: FutureBuilder<InsightsData>(
        future: _insights,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting &&
              !snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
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
            return const Center(child: Text('No insights available.'));
          }

          final data = snapshot.data!;

          return LayoutBuilder(
            builder: (context, viewport) {
              // Centre the content with padding, so the whole width scrolls
              // and the scrollbar sits at the right edge.
              final side = viewport.maxWidth > 1050
                  ? (viewport.maxWidth - 1050) / 2 + 24
                  : 24.0;

              return ScrollConfiguration(
                behavior: ScrollConfiguration.of(
                  context,
                ).copyWith(scrollbars: false),
                child: Scrollbar(
                  controller: _scrollController,
                  thumbVisibility: true,
                  trackVisibility: true,
                  interactive: true,
                  thickness: 10,
                  radius: const Radius.circular(5),
                  child: SingleChildScrollView(
                    controller: _scrollController,
                    physics: const AlwaysScrollableScrollPhysics(
                      parent: ClampingScrollPhysics(),
                    ),
                    padding: EdgeInsets.fromLTRB(side, 12, side, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Entrance(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              sectionTitle('Listening Overview'),
                              const SizedBox(height: 10),
                              periodFilter(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Entrance(delayMs: 80, child: statsGrid(data)),
                        const SizedBox(height: 18),
                        Entrance(
                          delayMs: 160,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              sectionTitle(
                                'Top 3 Songs',
                                onSeeMore: () =>
                                    openPage(InsightsSongsScreen(data: data)),
                              ),
                              const SizedBox(height: 8),
                              fadeOnChange(
                                data,
                                topThree([
                                  for (final song in data.songs.take(3))
                                    TopCard(
                                      rank: song.rank,
                                      imageUrl: song.imageUrl,
                                      title: song.title,
                                      subtitle: song.artist,
                                      plays: song.plays,
                                    ),
                                ], 'No songs played during this period.'),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 18),
                        Entrance(
                          delayMs: 240,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              sectionTitle(
                                'Top 3 Artists',
                                onSeeMore: () =>
                                    openPage(InsightsArtistsScreen(data: data)),
                              ),
                              const SizedBox(height: 8),
                              fadeOnChange(
                                data,
                                topThree([
                                  for (final artist in data.artists.take(3))
                                    TopCard(
                                      rank: artist.rank,
                                      imageUrl: artist.imageUrl,
                                      title: artist.name,
                                      plays: artist.plays,
                                      circular: true,
                                    ),
                                ], 'No artist information for this period.'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Widget statsGrid(InsightsData data) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? 4
            : constraints.maxWidth >= 420
                ? 2
                : 1;

        return GridView(
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            mainAxisExtent: 80,
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          shrinkWrap: true,
          primary: false,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            statCard('Total Plays', data.totalPlays, Icons.play_circle_fill),
            statCard('Unique Songs', data.uniqueSongs, Icons.music_note),
            statCard('Unique Artists', data.uniqueArtists, Icons.mic),
            statCard(
              'Listening Time',
              data.listened.inMinutes,
              Icons.timer,
              (m) => '${m ~/ 60}h ${m % 60}m',
            ),
          ],
        );
      },
    );
  }
}
