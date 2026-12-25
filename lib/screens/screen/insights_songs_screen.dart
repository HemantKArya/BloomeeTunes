import 'package:flutter/material.dart';
import 'package:Bloomee/screens/screen/insights_data.dart';
import 'package:Bloomee/screens/screen/insights_widgets.dart';

class InsightsSongsScreen extends StatelessWidget {
  const InsightsSongsScreen({super.key, required this.data});

  final InsightsData data;

  @override
  Widget build(BuildContext context) {
    return RankedListPage<SongStats>(
      title: 'Your songs',
      periodLabel: data.periodLabel,
      items: data.songs,
      name: (song) => song.title,
      subtitle: (song) => song.artist,
    );
  }
}
