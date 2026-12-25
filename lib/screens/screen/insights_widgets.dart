import 'package:flutter/material.dart';
import 'package:Bloomee/screens/screen/insights_data.dart';

const insightsBackground = Color(0xFF0A0E1F);
const insightsSurface = Color(0xFF151A33);
const insightsPink = Colors.pinkAccent;

// Respect the system "reduce animations" setting.
Duration _motion(BuildContext context, int ms) =>
    MediaQuery.of(context).disableAnimations
    ? Duration.zero
    : Duration(milliseconds: ms);

/// Fades and slides its child up once, after [delayMs].
class Entrance extends StatelessWidget {
  const Entrance({super.key, this.delayMs = 0, required this.child});

  final int delayMs;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final total = 450 + delayMs;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: _motion(context, total),
      curve: Interval(delayMs / total, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 24 * (1 - t)),
          child: child,
        ),
      ),
    );
  }
}

/// Counts from the previous value to the new one.
class CountUp extends StatelessWidget {
  const CountUp({super.key, required this.value, required this.format});

  final int value;
  final String Function(int) format;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.toDouble()),
      duration: _motion(context, 700),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Text(
        format(v.round()),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class HoverScale extends StatefulWidget {
  const HoverScale({super.key, this.scale = 1.03, required this.child});

  final double scale;
  final Widget child;

  @override
  State<HoverScale> createState() => _HoverScaleState();
}

class _HoverScaleState extends State<HoverScale> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedScale(
        scale: _hovered ? widget.scale : 1,
        duration: _motion(context, 150),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

/// Song or artist artwork with a fallback icon.
class Artwork extends StatelessWidget {
  const Artwork({
    super.key,
    required this.url,
    this.size = 48,
    this.circular = false,
  });

  final String? url;
  final double size;
  final bool circular;

  @override
  Widget build(BuildContext context) {
    final fallback = ColoredBox(
      color: Colors.white12,
      child: Icon(
        circular ? Icons.person : Icons.music_note,
        color: Colors.white70,
        size: size * 0.5,
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(circular ? size / 2 : 10),
      child: SizedBox(
        width: size,
        height: size,
        child: url == null
            ? fallback
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => fallback,
              ),
      ),
    );
  }
}

/// A flashcard for one of the top three, with the artwork as its background.
class TopCard extends StatelessWidget {
  const TopCard({
    super.key,
    required this.rank,
    required this.imageUrl,
    required this.title,
    this.subtitle,
    required this.plays,
    this.circular = false,
  });

  final int rank;
  final String? imageUrl;
  final String title;
  final String? subtitle;
  final int plays;

  /// True for artists, which changes the fallback icon.
  final bool circular;

  static const _gradients = [
    [Color(0xFFB4235F), Color(0xFF3B1452)],
    [Color(0xFF5B2A86), Color(0xFF172554)],
    [Color(0xFF1E4E8C), Color(0xFF151A33)],
  ];

  static const _shadows = [Shadow(color: Colors.black87, blurRadius: 6)];

  @override
  Widget build(BuildContext context) {
    // Shown when there is no artwork, and while it loads.
    final fallback = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: _gradients[(rank - 1) % _gradients.length],
        ),
      ),
      child: Center(
        child: Icon(
          circular ? Icons.person : Icons.music_note,
          color: Colors.white24,
          size: 96,
        ),
      ),
    );

    return HoverScale(
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          height: 216,
          child: Stack(
            fit: StackFit.expand,
            children: [
              fallback,
              if (imageUrl != null)
                Image.network(
                  imageUrl!,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity,
                  errorBuilder: (context, error, stack) =>
                      const SizedBox.shrink(),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.bottomCenter,
                    end: Alignment.topCenter,
                    colors: [
                      Color(0xF2000000),
                      Color(0x99000000),
                      Color(0x1A000000),
                    ],
                    stops: [0, 0.45, 1],
                  ),
                ),
              ),
              Positioned(
                top: 12,
                left: 14,
                child: Text(
                  '#$rank',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.w900,
                    shadows: _shadows,
                  ),
                ),
              ),
              Positioned(
                left: 14,
                right: 14,
                bottom: 12,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                        shadows: _shadows,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          shadows: _shadows,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Text(
                      playsLabel(plays),
                      style: const TextStyle(
                        color: insightsPink,
                        fontWeight: FontWeight.bold,
                        shadows: _shadows,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Full ranked list with search and play-count sorting.
class RankedListPage<T extends RankedStats> extends StatefulWidget {
  const RankedListPage({
    super.key,
    required this.title,
    required this.periodLabel,
    required this.items,
    required this.name,
    this.subtitle,
    this.circular = false,
  });

  final String title;
  final String periodLabel;
  final List<T> items;
  final String Function(T) name;
  final String Function(T)? subtitle;
  final bool circular;

  @override
  State<RankedListPage<T>> createState() => _RankedListPageState<T>();
}

class _RankedListPageState<T extends RankedStats>
    extends State<RankedListPage<T>> {
  final _scroll = ScrollController();
  String _query = '';
  bool _mostFirst = true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _query.trim().toLowerCase();
    var shown = widget.items.where((item) {
      final text = '${widget.name(item)} ${widget.subtitle?.call(item) ?? ''}';
      return text.toLowerCase().contains(query);
    }).toList();
    if (!_mostFirst) shown = shown.reversed.toList();

    return Scaffold(
      backgroundColor: insightsBackground,
      appBar: AppBar(
        backgroundColor: insightsBackground,
        title: Text(widget.title),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.periodLabel,
                      style: const TextStyle(color: insightsPink),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      onChanged: (value) => setState(() => _query = value),
                      decoration: const InputDecoration(
                        hintText: 'Search',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () =>
                            setState(() => _mostFirst = !_mostFirst),
                        icon: Icon(
                          _mostFirst
                              ? Icons.arrow_downward
                              : Icons.arrow_upward,
                        ),
                        label: Text(
                          _mostFirst ? 'Most played' : 'Least played',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: shown.isEmpty
                    ? Center(
                        child: Text(
                          widget.items.isEmpty
                              ? 'Nothing played in this period.'
                              : 'No matches. Try another search.',
                        ),
                      )
                    : Scrollbar(
                        controller: _scroll,
                        thumbVisibility: true,
                        child: ScrollConfiguration(
                          behavior: ScrollConfiguration.of(
                            context,
                          ).copyWith(scrollbars: false),
                          child: ListView.builder(
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                            itemCount: shown.length,
                            itemBuilder: (context, index) => _row(shown[index]),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _row(T item) {
    final subtitle = widget.subtitle?.call(item);

    return HoverScale(
      scale: 1.01,
      child: Card(
        color: insightsSurface,
        margin: const EdgeInsets.only(bottom: 4),
        child: ListTile(
          visualDensity: VisualDensity.compact,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: 42,
                child: Text(
                  '${item.rank}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              Artwork(url: item.imageUrl, circular: widget.circular),
            ],
          ),
          title: Text(
            widget.name(item),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: subtitle == null
              ? null
              : Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
          trailing: Text(
            playsLabel(item.plays),
            style: const TextStyle(
              color: insightsPink,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}
