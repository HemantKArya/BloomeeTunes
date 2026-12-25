import 'package:flutter/material.dart';
import 'package:Bloomee/screens/screen/insights_data.dart';
import 'package:Bloomee/screens/screen/insights_widgets.dart';

class InsightsArtistsScreen extends StatelessWidget {
  const InsightsArtistsScreen({super.key, required this.data});

  final InsightsData data;

  @override
  Widget build(BuildContext context) {
    return RankedListPage<ArtistStats>(
      title: 'Your artists',
      periodLabel: data.periodLabel,
      items: data.artists,
      name: (artist) => artist.name,
      circular: true,
    );
  }
}
