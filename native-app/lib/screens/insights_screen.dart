import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'anime_detail_screen.dart';
import 'insights_recap_screen.dart';

class InsightsScreen extends StatefulWidget {
  const InsightsScreen({super.key});
  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  bool loading = true;
  String? error;
  Map<String, dynamic> summary = const {};
  List<Map<String, dynamic>> genres = const [];
  List<Map<String, dynamic>> _sortedRecs = const [];
  List<Map<String, dynamic>> cleanupItems = const [];
  Map<String, int> _activityByDay = const {};
  List<int> _availableYears = [DateTime.now().year];
  int recOffset = 0;
  bool recLoading = false;
  String? cleanupBusyId;
  final ScrollController _recScroll = ScrollController();
  final ScrollController _cleanupScroll = ScrollController();
  int year = DateTime.now().year;
  String? day;
  List<Map<String, dynamic>> dayShows = const [];
  bool dayLoading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _recScroll.dispose();
    _cleanupScroll.dispose();
    super.dispose();
  }

  void _indexSummary(Map<String, dynamic> s) {
    final grid =
        (s['activityGrid'] as List?)
            ?.whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList() ??
        const [];
    final byDay = <String, int>{};
    final years = <int>{DateTime.now().year};
    for (final d in grid) {
      final ds = '${d['day']}';
      byDay[ds] = (d['count'] as num?)?.toInt() ?? 0;
      final y = int.tryParse(ds.split('-').first);
      if (y != null) years.add(y);
    }
    _activityByDay = byDay;
    _availableYears = years.toList()..sort((a, b) => b.compareTo(a));
    if (!_availableYears.contains(year)) {
      year = _availableYears.first;
    }
  }

  List<Map<String, dynamic>> _sortRecs(List<Map<String, dynamic>> raw) {
    return [...raw]..sort(
      (a, b) =>
          ((b['matchPct'] ?? 0) as num).compareTo((a['matchPct'] ?? 0) as num),
    );
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final r = await Future.wait([
        DangoApi.I.insightsSummary(),
        DangoApi.I.insightsGenreCards(),
        DangoApi.I.insightsRecommendations(),
        DangoApi.I.insightsCleanup(),
      ]);
      if (!mounted) return;
      final s = r[0] as Map<String, dynamic>;
      final g = (r[1] as List).cast<Map<String, dynamic>>();
      final recList = (r[2] as List).cast<Map<String, dynamic>>();
      final cleanup = (r[3] as List).cast<Map<String, dynamic>>();
      setState(() {
        summary = s;
        _indexSummary(s);
        genres = g;
        _sortedRecs = _sortRecs(recList);
        cleanupItems = cleanup;
        loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> _openDetail(Show show) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => AnimeDetailScreen(show: show)),
    );
    if (!mounted) return;
    await _load();
    if (day != null && mounted) await _loadDay(day!);
  }

  void _openRecap() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => InsightsRecapScreen(initialYear: year)),
    );
  }

  Future<void> _refreshRecs() async {
    setState(() => recLoading = true);
    try {
      final r = await DangoApi.I.insightsRecommendations(refresh: true);
      if (mounted) {
        setState(() {
          _sortedRecs = _sortRecs(r);
          recOffset = 0;
          recLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => recLoading = false);
    }
  }

  Future<void> _loadDay(String d) async {
    setState(() {
      day = d;
      dayLoading = true;
      dayShows = const [];
    });
    try {
      final r = await DangoApi.I.insightsDayEpisodes(d);
      final shows =
          (r['shows'] as List?)
              ?.whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList() ??
          const [];
      if (mounted) {
        setState(() {
          dayShows = shows;
          dayLoading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => dayLoading = false);
    }
  }

  Future<void> _cleanupAction(Map<String, dynamic> c, String action) async {
    final id = '${c['id']}';
    setState(() => cleanupBusyId = id);
    try {
      if (action == 'remove') {
        await DangoApi.I.mutate('watchlist.remove', {'id': id});
      } else {
        final status = action == 'hold'
            ? 'On Hold'
            : action == 'dropped'
            ? 'Dropped'
            : 'Watching';
        await DangoApi.I.mutate('watchlist.setStatus', {
          'id': id,
          'status': status,
        });
      }
      if (!mounted) return;
      setState(
        () => cleanupItems = cleanupItems
            .where((x) => '${x['id']}' != id)
            .toList(),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => cleanupBusyId = null);
    }
  }

  void _scrollBy(ScrollController c, double delta) {
    if (!c.hasClients) return;
    final target = (c.offset + delta).clamp(0.0, c.position.maxScrollExtent);
    c.animateTo(
      target,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _addRec(Map<String, dynamic> c) async {
    try {
      await DangoApi.I.mutate('watchlist.add', {
        'id': '${c['id']}',
        'name': c['title'] ?? '',
        'thumbnail': c['cover'] ?? '',
        'status': 'Planned',
        'type': c['format'] ?? 'TV',
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Added to Planned')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Widget _section(String title, {Widget? trailing}) =>
      SectionHeader(title, trailing: trailing);

  @override
  Widget build(BuildContext context) {
    if (loading) return const DetailSkeleton();
    if (error != null) return ErrorRetry(error!, onRetry: _load);
    final s = summary;
    final scheme = Theme.of(context).colorScheme;

    return RefreshIndicator(
      onRefresh: _load,
      child: LayoutBuilder(
        builder: (context, viewport) {
          final hPad = viewport.maxWidth >= Breakpoints.desktop ? 24.0 : 16.0;
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1280),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _header(s, scheme, viewport.maxWidth),
                    const SizedBox(height: 20),
                    _stats(s, scheme),
                    const SizedBox(height: 24),
                    _heatmap(scheme),
                    AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.topCenter,
                      child: day != null
                          ? _dayPanel(scheme)
                          : const SizedBox(width: double.infinity),
                    ),
                    const SizedBox(height: 24),
                    _charts(s, scheme),
                    const SizedBox(height: 24),
                    _genreCards(scheme),
                    const SizedBox(height: 24),
                    _recs(_sortedRecs, scheme),
                    const SizedBox(height: 24),
                    _cleanupSection(scheme),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _header(Map<String, dynamic> s, ColorScheme scheme, double maxWidth) {
    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'YOUR VIEWING HABITS',
          style: TextStyle(
            color: scheme.primary,
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Watch Insights',
          style: Theme.of(context).textTheme.headlineSmall
              ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
        ),
        const SizedBox(height: 4),
        Text(
          '${s['totalHours'] ?? 0}h  ·  ${s['totalEpisodes'] ?? 0} eps  ·  ${s['totalAnime'] ?? 0} shows',
          style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
        ),
      ],
    );

    final personaCard = Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.primaryContainer.withValues(alpha: .28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.primary.withValues(alpha: .28)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.person_outline, size: 20, color: scheme.primary),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'YOUR PERSONA',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                Text(
                  '${s['persona'] ?? 'Anime Fan'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: scheme.onSurface,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (maxWidth >= 640) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(child: titleBlock),
          const SizedBox(width: 16),
          personaCard,
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [titleBlock, const SizedBox(height: 12), personaCard],
    );
  }

  Widget _stat(
    String v,
    String l,
    IconData i,
    Color c,
    ColorScheme scheme,
    bool compact,
  ) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: compact ? 10 : 12,
      vertical: compact ? 8 : 10,
    ),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: scheme.outlineVariant.withValues(alpha: .25)),
    ),
    child: Row(
      children: [
        Container(
          width: compact ? 30 : 34,
          height: compact ? 30 : 34,
          decoration: BoxDecoration(
            color: c.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(i, size: compact ? 16 : 18, color: c),
        ),
        SizedBox(width: compact ? 8 : 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                v,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: compact ? 15 : 17,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                l,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: compact ? 11 : 12,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _stats(Map<String, dynamic> s, ColorScheme scheme) => LayoutBuilder(
    builder: (c, cons) {
      final cols = cons.maxWidth >= 960
          ? 4
          : cons.maxWidth >= 340
          ? 2
          : 1;
      final compact = cons.maxWidth < 460;
      final textScale = MediaQuery.textScalerOf(context).scale(1.0);
      final extent = ((compact ? 66.0 : 72.0) * textScale.clamp(1.0, 1.4))
          .ceilToDouble();
      final hsl = HSLColor.fromColor(scheme.primary);
      Color accent(int i) => hsl.withHue((hsl.hue + i * 36) % 360).toColor();
      final items = [
        _stat(
          '${s['totalHours'] ?? 0}h',
          'Watch Time',
          Icons.schedule,
          accent(0),
          scheme,
          compact,
        ),
        _stat(
          '${s['totalAnime'] ?? 0}',
          'Total Anime',
          Icons.collections_bookmark,
          accent(1),
          scheme,
          compact,
        ),
        _stat(
          '${s['totalEpisodes'] ?? 0}',
          'Episodes Watched',
          Icons.check_circle_outline,
          accent(2),
          scheme,
          compact,
        ),
        _stat(
          '${s['completionRate'] ?? 0}%',
          'Completion Rate',
          Icons.task_alt,
          accent(3),
          scheme,
          compact,
        ),
        _stat(
          '${s['completedAnime'] ?? 0}',
          'Completed Shows',
          Icons.live_tv,
          accent(4),
          scheme,
          compact,
        ),
        _stat(
          '${s['bingeFactor'] ?? 0}',
          'Max Daily Binge',
          Icons.local_fire_department,
          accent(5),
          scheme,
          compact,
        ),
        _stat(
          '${s['avgSessionMinutes'] ?? 0}m',
          'Avg. Session',
          Icons.timelapse,
          accent(6),
          scheme,
          compact,
        ),
        _stat(
          '${s['avgCompletionDays'] ?? 0}d',
          'Avg. Speed',
          Icons.speed,
          accent(7),
          scheme,
          compact,
        ),
      ];
      return GridView.count(
        crossAxisCount: cols,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        mainAxisExtent: extent,
        children: items,
      );
    },
  );

  Widget _heatmap(ColorScheme scheme) {
    return DangoPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _section(
            'Activity',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: _openRecap,
                  icon: const Icon(Icons.auto_awesome, size: 15),
                  label: const Text('Recaps'),
                ),
                const SizedBox(width: 6),
                DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    value: year,
                    isDense: true,
                    items: [
                      for (final y in _availableYears)
                        DropdownMenuItem(value: y, child: Text('$y')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => year = v);
                    },
                  ),
                ),
              ],
            ),
          ),
          _ActivityHeatmap(
            year: year,
            selectedDay: day,
            byDay: _activityByDay,
            scheme: scheme,
            onSelectDay: _loadDay,
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              Text(
                'Less',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(width: 6),
              for (final a in [0.0, .28, .5, .75, 1.0])
                Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: a == 0
                          ? scheme.surfaceContainerHighest.withValues(alpha: .7)
                          : scheme.primary.withValues(alpha: a),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              const SizedBox(width: 3),
              Text(
                'More',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _dayPanel(ColorScheme scheme) => Container(
    margin: const EdgeInsets.only(top: 12),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: scheme.primary.withValues(alpha: .3)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.calendar_today, size: 15, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                day ?? '',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            IconButton(
              visualDensity: VisualDensity.compact,
              onPressed: () => setState(() => day = null),
              icon: const Icon(Icons.close, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 4),
        if (dayLoading)
          const LinearProgressIndicator()
        else if (dayShows.isEmpty)
          Text(
            'Nothing recorded.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          )
        else ...[
          for (final show in dayShows.take(8))
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => _openDetail(
                Show(
                  id: '${show['id']}',
                  name: '${show['name']}',
                  thumbnail: '${show['thumbnail'] ?? ''}',
                  type: 'TV',
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: DangoImage(
                        '${show['thumbnail'] ?? ''}',
                        width: 40,
                        height: 54,
                        cacheWidth: 120,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${show['name'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            ((show['episodes'] as List?) ?? const [])
                                .map((e) => 'Ep $e')
                                .join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ],
    ),
  );

  Widget _chartBox(
    String title,
    Widget child,
    ColorScheme scheme, {
    String? subtitle,
  }) => DangoPanel(
    padding: const EdgeInsets.all(14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 13,
                ),
              ),
            ),
            if (subtitle != null)
              Text(
                subtitle,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );

  Widget _charts(Map<String, dynamic> s, ColorScheme scheme) {
    final hourly = (s['hourlyDist'] as List?) ?? const [];
    final seasonal = (s['seasonality'] as List?) ?? const [];
    final pop = ((s['popularityScore'] as num?)?.toDouble() ?? 0).clamp(
      0.0,
      10.0,
    );
    final months = const [
      'J',
      'F',
      'M',
      'A',
      'M',
      'J',
      'J',
      'A',
      'S',
      'O',
      'N',
      'D',
    ];
    final hourlyEntries = [
      for (final h in hourly)
        (
          label: '${(h as Map)['hour']}',
          value: ((h)['count'] as num?)?.toDouble() ?? 0.0,
          unit: 'eps',
        ),
    ];
    final seasonalEntries = [
      for (var i = 0; i < seasonal.length && i < months.length; i++)
        (
          label: months[i],
          value:
              (((seasonal[i] as Map)['seconds'] as num?)?.toDouble() ?? 0) /
              3600.0,
          unit: 'h',
        ),
    ];

    final tasteLabel = pop >= 7.5
        ? 'Mainstream'
        : pop >= 4.5
        ? 'Balanced'
        : pop >= 2.5
        ? 'Niche'
        : 'Underground';

    final timeChart = _chartBox(
      'Time Distribution (24h)',
      _InteractiveBarChart(
        entries: hourlyEntries,
        scheme: scheme,
        labelStride: 4,
      ),
      scheme,
    );

    final popChart = _chartBox(
      'Popularity Bias',
      SizedBox(
        height: 140,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                Text(
                  tasteLabel,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: .15),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${pop.toStringAsFixed(1)}/10',
                    style: TextStyle(
                      color: scheme.primary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: (pop / 10).clamp(0, 1),
                minHeight: 10,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  'Underground',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                Text(
                  'Mainstream',
                  style: TextStyle(
                    fontSize: 11,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      scheme,
    );

    final monthlyChart = _chartBox(
      'Monthly Activity',
      _InteractiveBarChart(
        entries: seasonalEntries,
        scheme: scheme,
        labelStride: 1,
        decimals: 1,
      ),
      scheme,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section('Patterns'),
        LayoutBuilder(
          builder: (c, cons) {
            if (cons.maxWidth >= 1020) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: timeChart),
                  const SizedBox(width: 10),
                  Expanded(child: popChart),
                  const SizedBox(width: 10),
                  Expanded(child: monthlyChart),
                ],
              );
            }
            if (cons.maxWidth >= 640) {
              return Column(
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: timeChart),
                      const SizedBox(width: 10),
                      Expanded(child: monthlyChart),
                    ],
                  ),
                  const SizedBox(height: 10),
                  popChart,
                ],
              );
            }
            return Column(
              children: [
                timeChart,
                const SizedBox(height: 10),
                popChart,
                const SizedBox(height: 10),
                monthlyChart,
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _genreCards(ColorScheme scheme) {
    if (genres.isEmpty) return const SizedBox.shrink();
    final count = genres.length > 6 ? 6 : genres.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section('Top Genres'),
        LayoutBuilder(
          builder: (c, cons) {
            final cols = cons.maxWidth >= 1020
                ? 3
                : cons.maxWidth >= 620
                ? 2
                : 1;
            final textScale = MediaQuery.textScalerOf(context).scale(1.0);
            final thumbH = cols == 1 ? 104.0 : 116.0;
            final cardH = (thumbH + 74 * textScale.clamp(1.0, 1.35))
                .ceilToDouble();
            return GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: count,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisExtent: cardH,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemBuilder: (_, i) {
                final g = genres[i];
                final shows =
                    (g['topShows'] as List?)?.whereType<Map>().toList() ??
                    const [];
                return DangoPanel(
                  padding: const EdgeInsets.all(12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '#${g['rank'] ?? i + 1} ${g['name'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${g['count'] ?? 0} eps  ·  ${g['timeWatched'] ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: scheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                      const Spacer(),
                      SizedBox(
                        height: thumbH,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: shows.length > 6 ? 6 : shows.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 6),
                          itemBuilder: (_, j) {
                            final show = shows[j];
                            final id = show['id']?.toString();
                            final poster = ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: AspectRatio(
                                aspectRatio: 2 / 3,
                                child: DangoImage(
                                  '${show['thumbnail'] ?? ''}',
                                  cacheWidth: 180,
                                ),
                              ),
                            );
                            if (id == null || id.isEmpty) return poster;
                            return InkWell(
                              borderRadius: BorderRadius.circular(8),
                              onTap: () => _openDetail(
                                Show(
                                  id: id,
                                  name: '${show['name'] ?? ''}',
                                  thumbnail: '${show['thumbnail'] ?? ''}',
                                  type: 'TV',
                                ),
                              ),
                              child: poster,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        ),
      ],
    );
  }

  Widget _recs(List<Map<String, dynamic>> recs, ColorScheme scheme) {
    if (recs.isEmpty && !recLoading) return const SizedBox.shrink();
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
    final total = recs.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section(
          'Recommended For You',
          trailing: Wrap(
            spacing: 0,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (total > 6)
                TextButton(
                  onPressed: () => setState(() => recOffset += 6),
                  child: const Text('Different picks'),
                ),
              IconButton(
                tooltip: 'Refresh',
                onPressed: recLoading ? null : _refreshRecs,
                icon: recLoading
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.primary,
                        ),
                      )
                    : const Icon(Icons.refresh),
              ),
              IconButton(
                tooltip: 'Scroll left',
                onPressed: () => _scrollBy(_recScroll, -320),
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Scroll right',
                onPressed: () => _scrollBy(_recScroll, 320),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 370 * scale,
          child: ListView.separated(
            controller: _recScroll,
            scrollDirection: Axis.horizontal,
            itemCount: total,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final r = recs[(recOffset + i) % total];
              final meta = [
                r['year'],
                r['format'],
                r['episodes'] != null ? '${r['episodes']}ep' : null,
              ].where((e) => e != null && '$e'.isNotEmpty).join(' · ');
              void openDetail() => _openDetail(
                Show(
                  id: '${r['id']}',
                  name: '${r['title'] ?? ''}',
                  thumbnail: '${r['cover'] ?? ''}',
                  type: '${r['format'] ?? 'TV'}',
                ),
              );
              return SizedBox(
                width: 150,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: openDetail,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: DangoImage(
                            '${r['cover'] ?? ''}',
                            cacheWidth: 320,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${r['title'] ?? ''}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${r['matchPct'] ?? 0}% match',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.primary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          minimumSize: const Size(0, 32),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                        ),
                        onPressed: () => _addRec(r),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Plan to Watch'),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _cleanupSection(ColorScheme scheme) {
    if (cleanupItems.isEmpty) return const SizedBox.shrink();
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 1.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _section(
          'Needs Cleanup',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Scroll left',
                onPressed: () => _scrollBy(_cleanupScroll, -320),
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: 'Scroll right',
                onPressed: () => _scrollBy(_cleanupScroll, 320),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 420 * scale,
          child: ListView.separated(
            controller: _cleanupScroll,
            scrollDirection: Axis.horizontal,
            itemCount: cleanupItems.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final c = cleanupItems[i];
              final title = TitlePrefs.display(
                '${c['name'] ?? ''}',
                c['nativeName']?.toString(),
                c['englishName']?.toString(),
              );
              final reason = c['reason'] == 'stale_watching'
                  ? 'Watching · inactive 90d+'
                  : c['reason'] == 'never_started'
                  ? '${c['status']} · no episodes watched'
                  : 'Completed · no episodes watched';
              final busy = cleanupBusyId == '${c['id']}';
              void openDetail() => _openDetail(
                Show(
                  id: '${c['id']}',
                  name: title,
                  thumbnail: '${c['thumbnail'] ?? ''}',
                  type: 'TV',
                  nativeName: c['nativeName']?.toString(),
                  englishName: c['englishName']?.toString(),
                ),
              );
              final compact = OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              );
              return SizedBox(
                width: 150,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: openDetail,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: AspectRatio(
                          aspectRatio: 2 / 3,
                          child: DangoImage(
                            '${c['thumbnail'] ?? ''}',
                            cacheWidth: 320,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      reason,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFFFFB86B),
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      c['lastActivity'] != null
                          ? 'Last watched ${'${c['lastActivity']}'.split('T').first}'
                          : 'No watch activity',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: scheme.onSurfaceVariant,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        if (c['status'] == 'Watching')
                          OutlinedButton(
                            style: compact,
                            onPressed: busy
                                ? null
                                : () => _cleanupAction(c, 'hold'),
                            child: const Text('On Hold'),
                          ),
                        if (c['status'] != 'Dropped')
                          OutlinedButton(
                            style: compact,
                            onPressed: busy
                                ? null
                                : () => _cleanupAction(c, 'dropped'),
                            child: const Text('Drop'),
                          ),
                        TextButton(
                          style: compact,
                          onPressed: busy
                              ? null
                              : () => _cleanupAction(c, 'remove'),
                          child: const Text('Remove'),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ActivityHeatmap extends StatefulWidget {
  final int year;
  final String? selectedDay;
  final Map<String, int> byDay;
  final ColorScheme scheme;
  final ValueChanged<String> onSelectDay;

  const _ActivityHeatmap({
    required this.year,
    required this.selectedDay,
    required this.byDay,
    required this.scheme,
    required this.onSelectDay,
  });

  @override
  State<_ActivityHeatmap> createState() => _ActivityHeatmapState();
}

class _ActivityHeatmapState extends State<_ActivityHeatmap> {
  final _scrollCtrl = ScrollController();
  late List<DateTime> _cells;
  late int _weeks;
  String? _hoveredDay;

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const _months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  @override
  void initState() {
    super.initState();
    _rebuildYear();
  }

  @override
  void didUpdateWidget(_ActivityHeatmap old) {
    super.didUpdateWidget(old);
    if (old.year != widget.year) {
      _hoveredDay = null;
      _rebuildYear();
    }
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _rebuildYear() {
    final start = DateTime(widget.year, 1, 1);
    final end = DateTime(widget.year, 12, 31);
    final first = start.subtract(Duration(days: start.weekday % 7));
    final list = <DateTime>[];
    for (
      var d = first;
      !d.isAfter(end) || d.weekday % 7 != 0;
      d = d.add(const Duration(days: 1))
    ) {
      if (d.isAfter(end) && d.weekday % 7 == 0) break;
      list.add(d);
    }
    _cells = list;
    _weeks = (list.length / 7).ceil();
  }

  static String _fmt(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  DateTime? _hitTest(Offset pos, double cell, double gap) {
    final step = cell + gap;
    final col = (pos.dx / step).floor();
    final row = ((pos.dy - 18) / step).floor();
    if (col < 0 || col >= _weeks || row < 0 || row >= 7) return null;
    if (pos.dx - col * step > cell || pos.dy - 18 - row * step > cell) {
      return null;
    }
    final idx = col * 7 + row;
    if (idx < 0 || idx >= _cells.length) return null;
    final d = _cells[idx];
    if (d.year != widget.year) return null;
    return d;
  }

  @override
  Widget build(BuildContext context) {
    const labelColW = 30.0;
    const gap = 3.0;
    const headerH = 18.0;

    return LayoutBuilder(
      builder: (context, cons) {
        final avail = (cons.maxWidth - labelColW).clamp(120.0, 2000.0);
        final cell = ((avail - (_weeks - 1) * gap) / _weeks).clamp(11.0, 18.0);
        final gridW = _weeks * (cell + gap) - gap;
        final gridH = headerH + 7 * (cell + gap) - gap;
        final needsScroll = gridW > avail;

        final canvas = Semantics(
          label: 'Activity heatmap for ${widget.year}',
          child: MouseRegion(
            cursor: _hoveredDay != null && (widget.byDay[_hoveredDay] ?? 0) > 0
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onHover: (e) {
              final d = _hitTest(e.localPosition, cell, gap);
              final next = d == null ? null : _fmt(d);
              if (next != _hoveredDay) setState(() => _hoveredDay = next);
            },
            onExit: (_) {
              if (_hoveredDay != null) setState(() => _hoveredDay = null);
            },
            child: GestureDetector(
              onTapUp: (e) {
                final d = _hitTest(e.localPosition, cell, gap);
                if (d == null) return;
                final ds = _fmt(d);
                if ((widget.byDay[ds] ?? 0) > 0) widget.onSelectDay(ds);
              },
              child: RepaintBoundary(
                child: CustomPaint(
                  size: Size(gridW, gridH),
                  painter: _HeatmapPainter(
                    cells: _cells,
                    year: widget.year,
                    weeks: _weeks,
                    cell: cell,
                    gap: gap,
                    headerH: headerH,
                    byDay: widget.byDay,
                    selectedDay: widget.selectedDay,
                    hoveredDay: _hoveredDay,
                    scheme: widget.scheme,
                    months: _months,
                  ),
                ),
              ),
            ),
          ),
        );

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: labelColW,
              height: gridH,
              child: Padding(
                padding: const EdgeInsets.only(top: headerH),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var r = 0; r < 7; r++)
                      SizedBox(
                        height: cell,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            r.isOdd ? _dayNames[r] : '',
                            style: TextStyle(
                              fontSize: 10,
                              color: widget.scheme.onSurfaceVariant,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Expanded(
              child: !needsScroll
                  ? canvas
                  : Scrollbar(
                      controller: _scrollCtrl,
                      thumbVisibility: true,
                      child: SingleChildScrollView(
                        controller: _scrollCtrl,
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.only(bottom: 14),
                        child: canvas,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _HeatmapPainter extends CustomPainter {
  final List<DateTime> cells;
  final int year;
  final int weeks;
  final double cell;
  final double gap;
  final double headerH;
  final Map<String, int> byDay;
  final String? selectedDay;
  final String? hoveredDay;
  final ColorScheme scheme;
  final List<String> months;

  _HeatmapPainter({
    required this.cells,
    required this.year,
    required this.weeks,
    required this.cell,
    required this.gap,
    required this.headerH,
    required this.byDay,
    required this.selectedDay,
    required this.hoveredDay,
    required this.scheme,
    required this.months,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final step = cell + gap;
    final paint = Paint()..style = PaintingStyle.fill;
    final highlightPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = scheme.onSurface;

    int? lastMonth;
    for (var i = 0; i < cells.length; i++) {
      final d = cells[i];
      final col = i ~/ 7;
      final row = i % 7;
      if (row == 0 && d.year == year && d.month != lastMonth) {
        lastMonth = d.month;
        final tp = TextPainter(
          text: TextSpan(
            text: months[d.month - 1],
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: scheme.onSurfaceVariant,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        tp.paint(canvas, Offset(col * step, 0));
      }
      if (d.year != year) continue;
      final ds =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final c = byDay[ds] ?? 0;
      paint.color = c <= 0
          ? scheme.surfaceContainerHighest.withValues(alpha: .7)
          : c <= 2
          ? scheme.primary.withValues(alpha: .28)
          : c <= 5
          ? scheme.primary.withValues(alpha: .5)
          : c <= 10
          ? scheme.primary.withValues(alpha: .75)
          : scheme.primary;
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(col * step, headerH + row * step, cell, cell),
        const Radius.circular(2.5),
      );
      canvas.drawRRect(rect, paint);
      if (ds == selectedDay || ds == hoveredDay) {
        canvas.drawRRect(rect, highlightPaint);
      }
    }
  }

  @override
  bool shouldRepaint(_HeatmapPainter old) =>
      old.year != year ||
      old.cell != cell ||
      old.selectedDay != selectedDay ||
      old.hoveredDay != hoveredDay ||
      old.byDay != byDay ||
      old.scheme != scheme;
}

class _InteractiveBarChart extends StatefulWidget {
  final List<({String label, double value, String unit})> entries;
  final ColorScheme scheme;
  final int labelStride;
  final int decimals;

  const _InteractiveBarChart({
    required this.entries,
    required this.scheme,
    this.labelStride = 1,
    this.decimals = 0,
  });

  @override
  State<_InteractiveBarChart> createState() => _InteractiveBarChartState();
}

class _InteractiveBarChartState extends State<_InteractiveBarChart> {
  int? _activeIdx;

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) {
      return SizedBox(
        height: 140,
        child: Center(
          child: Text(
            'No data yet',
            style: TextStyle(color: widget.scheme.onSurfaceVariant),
          ),
        ),
      );
    }
    final active = _activeIdx != null && _activeIdx! < widget.entries.length
        ? widget.entries[_activeIdx!]
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: 122,
          child: LayoutBuilder(
            builder: (context, cons) {
              void pick(Offset pos) {
                final i = (pos.dx / cons.maxWidth * widget.entries.length)
                    .floor()
                    .clamp(0, widget.entries.length - 1);
                if (i != _activeIdx) setState(() => _activeIdx = i);
              }

              return Semantics(
                label: 'Bar chart',
                child: MouseRegion(
                  onHover: (e) => pick(e.localPosition),
                  onExit: (_) => setState(() => _activeIdx = null),
                  child: GestureDetector(
                    onTapDown: (e) => pick(e.localPosition),
                    child: RepaintBoundary(
                      child: CustomPaint(
                        size: Size(cons.maxWidth, 122),
                        painter: _BarChartPainter(
                          entries: widget.entries,
                          scheme: widget.scheme,
                          activeIdx: _activeIdx,
                          labelStride: widget.labelStride,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 16,
          child: active == null
              ? const SizedBox.shrink()
              : Text(
                  '${active.label}: ${active.value.toStringAsFixed(widget.decimals)} ${active.unit}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: widget.scheme.primary,
                  ),
                ),
        ),
      ],
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<({String label, double value, String unit})> entries;
  final ColorScheme scheme;
  final int? activeIdx;
  final int labelStride;

  _BarChartPainter({
    required this.entries,
    required this.scheme,
    required this.activeIdx,
    required this.labelStride,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const labelH = 18.0;
    final chartH = size.height - labelH;
    final maxVal = entries.fold<double>(0, (m, e) => e.value > m ? e.value : m);

    final gridPaint = Paint()
      ..color = scheme.outlineVariant.withValues(alpha: .2)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, chartH), Offset(size.width, chartH), gridPaint);
    canvas.drawLine(
      Offset(0, chartH * 0.5),
      Offset(size.width, chartH * 0.5),
      gridPaint,
    );

    final slotW = size.width / entries.length;
    final barW = (slotW * 0.68).clamp(3.0, 24.0);
    final barPaint = Paint()..style = PaintingStyle.fill;

    for (var i = 0; i < entries.length; i++) {
      final v = entries[i].value;
      final h = maxVal <= 0
          ? 2.0
          : (v / maxVal * (chartH - 6)).clamp(2.0, chartH - 6);
      final x = i * slotW + (slotW - barW) / 2;
      final isActive = i == activeIdx;
      barPaint.color = isActive
          ? scheme.primary
          : scheme.primary.withValues(alpha: v > 0 ? .72 : .18);
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(x, chartH - h, barW, h),
          topLeft: const Radius.circular(3),
          topRight: const Radius.circular(3),
        ),
        barPaint,
      );

      final showLabel =
          i % labelStride == 0 ||
          (entries.length > 12 && i == entries.length - 1);
      if (showLabel) {
        final tp = TextPainter(
          text: TextSpan(
            text: entries[i].label,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
              color: isActive ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final lx = (i * slotW + (slotW - tp.width) / 2).clamp(
          0.0,
          size.width - tp.width,
        );
        tp.paint(canvas, Offset(lx, chartH + 4));
      }
    }
  }

  @override
  bool shouldRepaint(_BarChartPainter old) =>
      old.entries != entries ||
      old.activeIdx != activeIdx ||
      old.scheme != scheme;
}
