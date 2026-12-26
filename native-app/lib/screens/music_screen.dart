import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'music_player_screen.dart';
import 'radio_player_screen.dart';

enum _MusicTab { radio, anime }

class MusicScreen extends StatefulWidget {
  const MusicScreen({super.key});

  static final ValueNotifier<({String query, int id})?> launchRequest =
      ValueNotifier(null);

  static void openSearch(String query) {
    final q = query.trim();
    if (q.isEmpty) return;
    launchRequest.value = (query: q, id: (launchRequest.value?.id ?? 0) + 1);
  }

  @override
  State<MusicScreen> createState() => _MusicScreenState();
}

class _MusicScreenState extends State<MusicScreen> {
  static const _fallbackEntities = [
    MusicFilterOption('anime', 'Anime'),
    MusicFilterOption('theme', 'Theme'),
    MusicFilterOption('artist', 'Artist'),
    MusicFilterOption('series', 'Series'),
    MusicFilterOption('studio', 'Studio'),
  ];

  _MusicTab tab = _MusicTab.radio;
  int _handledLaunch = 0;

  final _stationSearch = TextEditingController();
  List<RadioStation> _stations = const [];
  List<RadioStation> _stationResults = const [];
  String _stationQuery = '';
  bool _stationsLoading = true;
  bool _stationSearching = false;
  String? _stationsError;

  final _musicSearch = TextEditingController();
  MusicFilters _filters = const MusicFilters();
  String _entity = 'anime';
  List<MusicShow> _shows = const [];
  int _page = 1;
  bool _hasNext = false;
  bool _musicLoading = true;
  String? _musicError;
  int _musicRequest = 0;

  String? _openedShowId;
  MusicEpisodes? _episodes;
  bool _episodesLoading = false;
  String? _episodesError;

  List<MusicFilterOption> get _entities =>
      _filters.entities.isNotEmpty ? _filters.entities : _fallbackEntities;

  @override
  void initState() {
    super.initState();
    final launch = MusicScreen.launchRequest.value;
    if (launch != null) {
      _handledLaunch = launch.id;
      tab = _MusicTab.anime;
      _entity = 'anime';
      _musicSearch.text = launch.query;
    }
    MusicScreen.launchRequest.addListener(_onLaunchRequest);
    _stationSearch.addListener(_onStationTextChanged);
    _musicSearch.addListener(_onMusicTextChanged);
    _loadStations();
    _loadFilters();
    _loadMusic(reset: true);
  }

  @override
  void dispose() {
    MusicScreen.launchRequest.removeListener(_onLaunchRequest);
    _stationSearch.removeListener(_onStationTextChanged);
    _musicSearch.removeListener(_onMusicTextChanged);
    _stationSearch.dispose();
    _musicSearch.dispose();
    super.dispose();
  }

  void _onLaunchRequest() {
    final req = MusicScreen.launchRequest.value;
    if (req == null || req.id == _handledLaunch || !mounted) return;
    _handledLaunch = req.id;
    setState(() {
      tab = _MusicTab.anime;
      _entity = 'anime';
      _openedShowId = null;
      _episodes = null;
      _episodesError = null;
    });
    _musicSearch.value = TextEditingValue(
      text: req.query,
      selection: TextSelection.collapsed(offset: req.query.length),
    );
    _loadMusic(reset: true);
  }

  void _onStationTextChanged() {
    if (mounted) setState(() {});
  }

  void _onMusicTextChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadStations() async {
    setState(() {
      _stationsLoading = true;
      _stationsError = null;
    });
    try {
      final list = await DangoApi.I.radioStations();
      if (!mounted) return;
      setState(() {
        _stations = list;
        _stationsLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stationsError = '$e';
        _stationsLoading = false;
      });
    }
  }

  Future<void> _searchStations() async {
    final q = _stationSearch.text.trim();
    if (q.isEmpty) {
      setState(() {
        _stationQuery = '';
        _stationResults = const [];
        _stationsError = null;
      });
      return;
    }
    setState(() {
      _stationSearching = true;
      _stationsError = null;
    });
    try {
      final list = await DangoApi.I.radioSearch(q);
      if (!mounted) return;
      setState(() {
        _stationQuery = q;
        _stationResults = list;
        _stationSearching = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stationQuery = q;
        _stationResults = const [];
        _stationsError = '$e';
        _stationSearching = false;
      });
    }
  }

  void _openStation(RadioStation station, List<RadioStation> queue) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => RadioPlayerScreen(
          stations: queue.isEmpty ? _stations : queue,
          initialStation: station,
        ),
      ),
    );
  }

  Future<void> _loadFilters() async {
    try {
      final filters = await DangoApi.I.musicFilters();
      if (!mounted) return;
      setState(() => _filters = filters);
      if (filters.entities.isNotEmpty &&
          !filters.entities.any((e) => e.value == _entity)) {
        setState(() => _entity = filters.entities.first.value);
        await _loadMusic(reset: true);
      }
    } catch (_) {}
  }

  Future<void> _loadMusic({bool reset = false, bool append = false}) async {
    final request = ++_musicRequest;
    if (reset) {
      setState(() {
        _shows = const [];
        _page = 1;
        _hasNext = false;
        _musicLoading = true;
        _musicError = null;
        _openedShowId = null;
        _episodes = null;
        _episodesError = null;
      });
    } else {
      setState(() {
        _musicLoading = true;
        _musicError = null;
      });
    }
    final nextPage = reset ? 1 : _page + 1;
    try {
      final result = await DangoApi.I.musicBrowse(
        q: _musicSearch.text.trim(),
        page: nextPage,
        entity: _entity,
      );
      if (!mounted || request != _musicRequest) return;
      setState(() {
        _shows = append ? [..._shows, ...result.shows] : result.shows;
        _page = nextPage;
        _hasNext = result.hasNext;
        _musicLoading = false;
      });
    } catch (e) {
      if (!mounted || request != _musicRequest) return;
      setState(() {
        _musicError = '$e';
        _musicLoading = false;
      });
    }
  }

  void _refreshMusic() {
    _loadFilters();
    _loadMusic(reset: true);
  }

  void _selectEntity(String value) {
    if (_entity == value) return;
    setState(() {
      _entity = value;
      _openedShowId = null;
      _episodes = null;
      _episodesError = null;
    });
    _loadMusic(reset: true);
  }

  Future<void> _loadEpisodes(MusicShow show) async {
    setState(() {
      _episodesLoading = true;
      _episodesError = null;
    });
    try {
      final episodes = await DangoApi.I.musicEpisodes(show.id);
      if (!mounted || _openedShowId != show.id) return;
      setState(() {
        _episodes = episodes;
        _episodesLoading = false;
      });
    } catch (e) {
      if (!mounted || _openedShowId != show.id) return;
      setState(() {
        _episodesError = '$e';
        _episodesLoading = false;
      });
    }
  }

  void _toggleShow(MusicShow show) {
    if (_openedShowId == show.id) {
      setState(() {
        _openedShowId = null;
        _episodes = null;
        _episodesError = null;
        _episodesLoading = false;
      });
      return;
    }
    setState(() {
      _openedShowId = show.id;
      _episodes = null;
      _episodesError = null;
    });
    _loadEpisodes(show);
  }

  void _openEpisode(MusicShow show, MusicEpisodes episodes, String episode) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MusicPlayerScreen(
          show: show,
          episodes: episodes,
          initialEpisode: episode,
          provider: episodes.provider,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final compact = MediaQuery.sizeOf(context).width < 520;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.headphones, color: scheme.primary, size: 28),
                  const SizedBox(width: 8),
                  Text(
                    'Music',
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SegmentedButton<_MusicTab>(
                  showSelectedIcon: false,
                  segments: [
                    const ButtonSegment(
                      value: _MusicTab.radio,
                      icon: Icon(Icons.radio),
                      label: Text('Radio'),
                    ),
                    ButtonSegment(
                      value: _MusicTab.anime,
                      icon: const Icon(Icons.music_note),
                      label: Text(compact ? 'Anime' : 'Anime OP/EDs'),
                    ),
                  ],
                  selected: {tab},
                  onSelectionChanged: (s) => setState(() => tab = s.first),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: tab == _MusicTab.radio ? _radioBody() : _animeBody()),
      ],
    );
  }

  Widget _radioBody() {
    final scheme = Theme.of(context).colorScheme;
    final hasQuery = _stationQuery.isNotEmpty;
    final list = hasQuery ? _stationResults : _stations;
    final loading = hasQuery ? _stationSearching : _stationsLoading;
    final error = _stationsError;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _stationSearch,
                  decoration: InputDecoration(
                    hintText: 'Search stations (anime, j-pop, k-pop...)',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _stationSearch.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _stationSearch.clear();
                              setState(() {
                                _stationQuery = '';
                                _stationResults = const [];
                                _stationsError = null;
                              });
                            },
                          ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _searchStations(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: _searchStations,
              ),
            ],
          ),
        ),
        Expanded(
          child: loading && list.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : error != null && list.isEmpty
              ? ErrorRetry(
                  error,
                  onRetry: hasQuery ? _searchStations : _loadStations,
                )
              : list.isEmpty
              ? EmptyState(
                  icon: Icons.podcasts,
                  message: hasQuery
                      ? 'No stations found'
                      : 'No stations available',
                  hint: hasQuery ? 'Try another search.' : null,
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final station = list[i];
                    return Material(
                      color: scheme.surfaceContainerLow,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: scheme.outlineVariant.withValues(alpha: 0.25),
                        ),
                      ),
                      child: ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: DangoImage(
                            station.imageUrl,
                            width: 44,
                            height: 44,
                            placeholderIcon: Icons.podcasts,
                          ),
                        ),
                        title: Text(
                          station.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: station.subtitle.isEmpty
                            ? null
                            : Text(
                                station.subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                        trailing: Icon(
                          Icons.play_circle_outline,
                          color: scheme.primary,
                        ),
                        onTap: () => _openStation(station, list),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _animeBody() {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _musicSearch,
                  decoration: InputDecoration(
                    hintText: 'Search anime, theme, artist...',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _musicSearch.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.clear, size: 18),
                            onPressed: () {
                              _musicSearch.clear();
                              _loadMusic(reset: true);
                            },
                          ),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onSubmitted: (_) => _loadMusic(reset: true),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: () => _loadMusic(reset: true),
              ),
              const SizedBox(width: 4),
              IconButton.outlined(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
                onPressed: _refreshMusic,
              ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            children: [
              for (final entity in _entities)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(entity.label),
                    selected: _entity == entity.value,
                    onSelected: (_) => _selectEntity(entity.value),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: _musicLoading && _shows.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _musicError != null && _shows.isEmpty
              ? ErrorRetry(_musicError!, onRetry: () => _loadMusic(reset: true))
              : _shows.isEmpty
              ? const EmptyState(
                  icon: Icons.music_off,
                  message: 'No music found',
                  hint: 'Try a different search or category.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                  itemCount: _shows.length + 1,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    if (i == _shows.length) return _musicFooter();
                    return _showCard(_shows[i], scheme);
                  },
                ),
        ),
      ],
    );
  }

  Widget _musicFooter() {
    if (_musicError != null) {
      return ErrorRetry(
        _musicError!,
        onRetry: () => _loadMusic(append: true, reset: false),
      );
    }
    if (_musicLoading) {
      return const Padding(
        padding: EdgeInsets.all(12),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (!_hasNext) return const SizedBox(height: 4);
    return Center(
      child: OutlinedButton(
        onPressed: () => _loadMusic(append: true),
        child: Text('Load more (page ${_page + 1})'),
      ),
    );
  }

  Widget _showCard(MusicShow show, ColorScheme scheme) {
    final open = _openedShowId == show.id;
    final meta = [
      if (show.type?.isNotEmpty == true) show.type!,
      if (show.year != null) '${show.year}',
      if (open && _episodes != null)
        '${_episodes!.details.length} '
            '${_episodes!.details.length == 1 ? 'track' : 'tracks'}',
    ].join(' · ');
    return Material(
      color: scheme.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.25)),
      ),
      child: Column(
        children: [
          ListTile(
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: DangoImage(
                show.thumbnail,
                width: 48,
                height: 48,
                placeholderIcon: Icons.headphones,
              ),
            ),
            title: Text(
              show.displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: meta.isEmpty
                ? null
                : Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis),
            trailing: Icon(
              open ? Icons.expand_less : Icons.expand_more,
              color: open ? scheme.primary : null,
            ),
            onTap: () => _toggleShow(show),
          ),
          if (open) _episodesSection(show),
        ],
      ),
    );
  }

  Widget _episodesSection(MusicShow show) {
    final scheme = Theme.of(context).colorScheme;
    if (_episodesLoading) {
      return const Padding(
        padding: EdgeInsets.all(16),
        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
      );
    }
    if (_episodesError != null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: ErrorRetry(_episodesError!, onRetry: () => _loadEpisodes(show)),
      );
    }
    final episodes = _episodes;
    if (episodes == null) return const SizedBox.shrink();
    final details = episodes.details;
    if (details.isEmpty) {
      return const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Align(
          alignment: Alignment.centerLeft,
          child: Text('No tracks found.'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (episodes.description.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              episodes.description,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
        for (var i = 0; i < details.length; i++)
          ListTile(
            dense: true,
            leading: Text('${i + 1}'.padLeft(2, '0')),
            title: Text(
              details[i].displayTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: _episodeMeta(details[i]).isEmpty
                ? null
                : Text(
                    _episodeMeta(details[i]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            trailing: Icon(Icons.play_circle_outline, color: scheme.primary),
            onTap: () => _openEpisode(show, episodes, details[i].number),
          ),
        const SizedBox(height: 6),
      ],
    );
  }

  String _episodeMeta(MusicEpisodeDetail item) => [
    item.slug ??
        (item.type != null ? '${item.type}${item.sequence ?? ''}' : ''),
    ...item.artists,
  ].where((s) => s.isNotEmpty).join(' · ');
}
