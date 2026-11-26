import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'player_screen.dart';

enum _ContentType { anime, manga, tv, asmr }

enum _Tab { latest, season, trending, week }

const _formatOptions = {
  'TV': 'TV',
  'ONA': 'ONA',
  'OVA': 'OVA',
  'MOVIE': 'Movie',
  'ALL': 'All',
};

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  _ContentType contentType = _ContentType.anime;
  _Tab tab = _Tab.latest;

  List<ContinueItem> continueItems = const [];
  List<Show> browseItems = const [];
  bool browseLoading = true;
  String? browseError;

  String latestFormat = 'TV';
  String seasonFormat = 'TV';
  int seasonPage = 1;
  bool seasonHasNext = false;
  String trendingSort = 'TRENDING_DESC';

  List<Show> scheduleItems = const [];
  bool scheduleLoading = true;
  String? scheduleError;
  String scheduleFormat = 'TV';
  late DateTime scheduleDate = _today();

  final _dayController = ScrollController();
  bool _lockPageScroll = false;

  static DateTime _today() {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static String _dateString(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  List<DateTime> get _days => [
    for (var i = -6; i <= 6; i++) _today().add(Duration(days: i)),
  ];

  @override
  void initState() {
    super.initState();
    _loadContinue();
    _loadBrowse();
    _loadSchedule();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_dayController.hasClients) {
        _dayController.jumpTo(6 * 72);
      }
    });
  }

  @override
  void dispose() {
    _dayController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([_loadContinue(), _loadBrowse(), _loadSchedule()]);
  }

  Future<void> _loadContinue() async {
    try {
      final items = await DangoApi.I.continueWatching();
      if (mounted) setState(() => continueItems = items);
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    }
  }

  Future<void> _loadBrowse() async {
    setState(() {
      browseLoading = true;
      browseError = null;
    });
    try {
      final List<Show> items;
      var hasNext = false;
      switch (tab) {
        case _Tab.latest:
          items = await DangoApi.I.latestReleases(format: latestFormat);
        case _Tab.season:
          items = await DangoApi.I.seasonal(
            format: seasonFormat,
            page: seasonPage,
            size: 14,
          );
          hasNext = items.length >= 14;
        case _Tab.trending:
          items = await DangoApi.I.popularList(sort: trendingSort);
        case _Tab.week:
          items = await DangoApi.I.thisWeek();
      }
      if (!mounted) return;
      setState(() {
        browseItems = items;
        seasonHasNext = hasNext;
        browseLoading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (!mounted) return;
      setState(() {
        browseError = e.message;
        browseLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        browseError = '$e';
        browseLoading = false;
      });
    }
  }

  Future<void> _loadSchedule() async {
    setState(() {
      scheduleLoading = true;
      scheduleError = null;
    });
    try {
      final items = await DangoApi.I.schedule(
        _dateString(scheduleDate),
        format: scheduleFormat,
      );
      if (!mounted) return;
      setState(() {
        scheduleItems = items;
        scheduleLoading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (!mounted) return;
      setState(() {
        scheduleError = e.message;
        scheduleLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        scheduleError = '$e';
        scheduleLoading = false;
      });
    }
  }

  void _selectTab(_Tab next) {
    if (next == tab) return;
    setState(() {
      tab = next;
      seasonPage = 1;
    });
    _loadBrowse();
  }

  (String, String, String) get _browseMeta => switch (tab) {
    _Tab.latest => ('Latest Releases', 'Fresh episodes', 'No releases found.'),
    _Tab.season => ('Current Season', 'This season', 'No shows this season.'),
    _Tab.trending => ('Trending', 'Discover', 'No trending shows.'),
    _Tab.week => ('This Week', 'Aired this week', 'No episodes this week.'),
  };

  Widget? get _browseControls => switch (tab) {
    _Tab.latest => SectionDropdown(
      value: latestFormat,
      options: _formatOptions,
      onChanged: (v) {
        setState(() => latestFormat = v);
        _loadBrowse();
      },
    ),
    _Tab.season => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SectionDropdown(
          value: seasonFormat,
          options: _formatOptions,
          onChanged: (v) {
            setState(() {
              seasonFormat = v;
              seasonPage = 1;
            });
            _loadBrowse();
          },
        ),
        IconButton(
          tooltip: 'Previous page',
          icon: const Icon(Icons.arrow_back_ios, size: 18),
          onPressed: seasonPage <= 1 || browseLoading
              ? null
              : () {
                  setState(() => seasonPage--);
                  _loadBrowse();
                },
        ),
        Text('Page $seasonPage'),
        IconButton(
          tooltip: 'Next page',
          icon: const Icon(Icons.arrow_forward_ios, size: 18),
          onPressed: !seasonHasNext || browseLoading
              ? null
              : () {
                  setState(() => seasonPage++);
                  _loadBrowse();
                },
        ),
      ],
    ),
    _Tab.trending => SectionDropdown(
      value: trendingSort,
      options: const {
        'TRENDING_DESC': 'Trending',
        'POPULARITY_DESC': 'All Time',
      },
      onChanged: (v) {
        setState(() => trendingSort = v);
        _loadBrowse();
      },
    ),
    _Tab.week => null,
  };

  String? _epBadge(Show s) =>
      s.episodeNumber != null ? 'EP ${s.episodeNumber}' : null;

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];
  static const _monthNames = [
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

  String _dayTitle(DateTime d) =>
      '${_dayNames[d.weekday % 7]}, ${_monthNames[d.month - 1]} ${d.day}';

  Widget _dayButton(DateTime d) {
    final today = _today();
    final yesterday = today.subtract(const Duration(days: 1));
    final selected = d == scheduleDate;
    final label = d == today
        ? 'Today'
        : d == yesterday
        ? 'Yest'
        : _dayNames[d.weekday % 7];
    final scheme = Theme.of(context).colorScheme;
    final textColor = selected ? scheme.onPrimaryContainer : null;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        setState(() => scheduleDate = d);
        _loadSchedule();
      },
      child: Container(
        decoration: BoxDecoration(
          color: selected
              ? scheme.primaryContainer
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _monthNames[d.month - 1],
              style: TextStyle(fontSize: 11, color: textColor),
            ),
            Text(
              '${d.day}',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: textColor,
              ),
            ),
            Text(label, style: TextStyle(fontSize: 11, color: textColor)),
          ],
        ),
      ),
    );
  }

  Widget _daySelector() {
    if (MediaQuery.sizeOf(context).width < 600) {
      final week = [
        for (var i = -3; i <= 3; i++) _today().add(Duration(days: i)),
      ];
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          height: 72,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < week.length; i++) ...[
                Expanded(child: _dayButton(week[i])),
                if (i < week.length - 1) const SizedBox(width: 6),
              ],
            ],
          ),
        ),
      );
    }
    return SizedBox(
      height: 72,
      child: WheelDragScroll(
        controller: _dayController,
        onHoverChanged: (h) => setState(() => _lockPageScroll = h),
        child: ListView.separated(
          controller: _dayController,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          scrollDirection: Axis.horizontal,
          itemCount: _days.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, i) =>
              SizedBox(width: 64, child: _dayButton(_days[i])),
        ),
      ),
    );
  }

  Widget _contentSwitcher(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 600;
    final options = compact
        ? const [
            (_ContentType.anime, 'Anime'),
            (_ContentType.manga, 'Manga'),
            (_ContentType.tv, 'TV'),
            (_ContentType.asmr, 'ASMR'),
          ]
        : const [
            (_ContentType.anime, 'Anime'),
            (_ContentType.manga, 'Manga'),
            (_ContentType.tv, 'TV & Movies'),
            (_ContentType.asmr, 'ASMR'),
          ];
    return SegmentedButton<_ContentType>(
      segments: [
        for (final (value, label) in options)
          ButtonSegment(value: value, label: Text(label)),
      ],
      selected: {contentType},
      onSelectionChanged: (s) => setState(() => contentType = s.first),
      showSelectedIcon: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        physics: _lockPageScroll ? const NeverScrollableScrollPhysics() : null,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: _contentSwitcher(context),
          ),
          if (contentType != _ContentType.anime)
            Padding(
              padding: const EdgeInsets.all(32),
              child: Center(
                child: Text(switch (contentType) {
                  _ContentType.manga =>
                    'Manga is not available in the Flutter app yet.',
                  _ContentType.tv =>
                    'TV & Movies are not available in the Flutter app yet.',
                  _ContentType.asmr =>
                    'ASMR is not available in the Flutter app yet.',
                  _ContentType.anime => '',
                }, textAlign: TextAlign.center),
              ),
            )
          else ...[
            if (continueItems.isNotEmpty)
              CarouselSection(
                'Continue Watching',
                continueItems.map((c) => c.show).toList(),
                eyebrow: 'Pick up where you left off',
                badge: (s) =>
                    'EP ${continueItems.firstWhere((c) => c.show.id == s.id).episodeNumber}',
                onTap: (s) {
                  final item = continueItems.firstWhere(
                    (c) => c.show.id == s.id,
                  );
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => PlayerScreen(
                        show: item.show,
                        episodeNumber: item.episodeNumber,
                        episodes: const [],
                        mode: 'sub',
                      ),
                    ),
                  );
                },
                onHoverChanged: (h) => setState(() => _lockPageScroll = h),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
              child: SegmentedButton<_Tab>(
                segments: const [
                  ButtonSegment(value: _Tab.latest, label: Text('Latest')),
                  ButtonSegment(value: _Tab.season, label: Text('Seasonal')),
                  ButtonSegment(value: _Tab.trending, label: Text('Trending')),
                  ButtonSegment(value: _Tab.week, label: Text('This Week')),
                ],
                selected: {tab},
                onSelectionChanged: (s) => _selectTab(s.first),
                showSelectedIcon: false,
              ),
            ),
            CarouselSection(
              _browseMeta.$1,
              browseItems,
              eyebrow: _browseMeta.$2,
              loading: browseLoading,
              error: browseError,
              emptyMessage: _browseMeta.$3,
              badge: tab == _Tab.week ? _epBadge : null,
              controls: _browseControls,
              onHoverChanged: (h) => setState(() => _lockPageScroll = h),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Never miss an episode',
                            style: Theme.of(context).textTheme.labelMedium
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                          Text(
                            'Episode Schedule',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ],
                      ),
                      SectionDropdown(
                        value: scheduleFormat,
                        options: _formatOptions,
                        onChanged: (v) {
                          setState(() => scheduleFormat = v);
                          _loadSchedule();
                        },
                      ),
                    ],
                  ),
                ),
                _daySelector(),
                CarouselSection(
                  _dayTitle(scheduleDate),
                  scheduleItems,
                  loading: scheduleLoading,
                  error: scheduleError,
                  emptyMessage: 'No episodes scheduled for this day.',
                  badge: _epBadge,
                  onHoverChanged: (h) => setState(() => _lockPageScroll = h),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
