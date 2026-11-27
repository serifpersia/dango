import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';

enum _TvTab { latest, trending }

const _trendingSorts = {
  'trending_week': 'Trending Now',
  'trending_day': 'Trending Today',
  'popular': 'Popular All Time',
  'top_rated': 'Top Rated',
};

const _mediaTypes = {'multi': 'All', 'tv': 'TV Shows', 'movie': 'Movies'};

class TvHomeView extends StatefulWidget {
  final int refreshTick;
  final ValueChanged<bool>? onHoverChanged;

  const TvHomeView({super.key, this.refreshTick = 0, this.onHoverChanged});

  @override
  State<TvHomeView> createState() => _TvHomeViewState();
}

class _TvHomeViewState extends State<TvHomeView> {
  _TvTab tab = _TvTab.latest;
  String latestType = 'tv';
  String trendingSort = 'trending_week';
  String trendingType = 'multi';

  List<Show> items = const [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(TvHomeView old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final List<Show> next;
      if (tab == _TvTab.latest) {
        next = await DangoApi.I.tvSearch(
          type: latestType,
          sortBy: 'primary_release_date.desc',
        );
      } else if (trendingSort.startsWith('trending_')) {
        next = await DangoApi.I.tvTrending(
          mediaType: trendingType == 'multi' ? 'all' : trendingType,
          timeWindow: trendingSort == 'trending_day' ? 'day' : 'week',
        );
      } else {
        next = await DangoApi.I.tvSearch(
          type: trendingType,
          sortBy: trendingSort == 'top_rated'
              ? 'vote_average.desc'
              : 'popularity.desc',
        );
      }
      if (!mounted) return;
      setState(() {
        items = next;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = '$e';
        loading = false;
      });
    }
  }

  Widget get _controls => tab == _TvTab.latest
      ? SectionDropdown(
          value: latestType,
          options: const {'tv': 'TV Shows', 'movie': 'Movies'},
          onChanged: (v) {
            setState(() => latestType = v);
            _load();
          },
        )
      : Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SectionDropdown(
              value: trendingSort,
              options: _trendingSorts,
              onChanged: (v) {
                setState(() => trendingSort = v);
                _load();
              },
            ),
            SectionDropdown(
              value: trendingType,
              options: _mediaTypes,
              onChanged: (v) {
                setState(() => trendingType = v);
                _load();
              },
            ),
          ],
        );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: LayoutBuilder(
            builder: (context, c) {
              final compact = c.maxWidth < 430;
              return SegmentedButton<_TvTab>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: _TvTab.latest,
                    tooltip: 'Latest Releases',
                    icon: compact ? null : const Icon(Icons.fiber_new_outlined),
                    label: compact
                        ? const Icon(Icons.fiber_new_outlined)
                        : const Text('Latest Releases'),
                  ),
                  ButtonSegment(
                    value: _TvTab.trending,
                    tooltip: 'Trending',
                    icon: compact ? null : const Icon(Icons.trending_up),
                    label: compact
                        ? const Icon(Icons.trending_up)
                        : const Text('Trending'),
                  ),
                ],
                selected: {tab},
                onSelectionChanged: (s) {
                  if (s.first == tab) return;
                  setState(() => tab = s.first);
                  _load();
                },
              );
            },
          ),
        ),
        CarouselSection(
          tab == _TvTab.latest ? 'Latest Releases' : 'Trending',
          items,
          eyebrow: tab == _TvTab.latest ? 'Fresh picks' : 'Discover',
          loading: loading,
          error: error,
          emptyMessage: 'Nothing found.',
          controls: _controls,
          onHoverChanged: widget.onHoverChanged,
        ),
      ],
    );
  }
}
