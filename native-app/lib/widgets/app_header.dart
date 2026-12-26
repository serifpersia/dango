import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/update_service.dart';
import '../screens/anime_detail_screen.dart';
import '../screens/asmr_detail_screen.dart';
import '../screens/manga_info_screen.dart';
import '../screens/tv_detail_screen.dart';
import 'common.dart';
import 'notification_bell.dart';

class AppHeader extends StatefulWidget {
  final bool visible;
  final bool scrolled;
  final VoidCallback onMenu;
  final void Function(bool) onHover;
  final void Function(bool) onFocusChange;
  final void Function(String) onSeeAllSearch;
  final VoidCallback onOpenProfile;
  final int index;
  final List<({String label, IconData icon, IconData selectedIcon})>
  destinations;
  final ValueChanged<int> onNavigate;

  const AppHeader({
    super.key,
    required this.visible,
    required this.scrolled,
    required this.onMenu,
    required this.onHover,
    required this.onFocusChange,
    required this.onSeeAllSearch,
    required this.onOpenProfile,
    required this.index,
    required this.destinations,
    required this.onNavigate,
  });

  @override
  State<AppHeader> createState() => _AppHeaderState();
}

class _AppHeaderState extends State<AppHeader> {
  final _q = TextEditingController();
  final _focus = FocusNode();
  final _link = LayerLink();
  final _fieldKey = GlobalKey();
  Timer? _debounce;
  OverlayEntry? _overlay;
  List<Show> _shows = const [];
  List<AsmrWork> _works = const [];
  bool _loading = false;
  AppContentType _ct = AppContentType.anime;
  Profile? _profile;

  @override
  void initState() {
    super.initState();
    _q.addListener(_onChanged);
    widget.onFocusChange(_focus.hasFocus);
    _focus.addListener(() {
      if (mounted) setState(() {});
      widget.onFocusChange(_focus.hasFocus);
      if (_focus.hasFocus && _q.text.trim().length >= 2) {
        _showOverlay();
      } else if (!_focus.hasFocus) {
        _scheduleRemove();
      }
    });
    _loadProfile();
  }

  Future<void> _loadProfile() async {
    try {
      final p = await DangoApi.I.currentProfile();
      if (mounted) setState(() => _profile = p);
    } catch (_) {}
  }

  ImageProvider? _avatarImage() {
    final img = _profile?.image;
    if (img == null || img.isEmpty) return null;
    if (img.startsWith('data:')) {
      final i = img.indexOf(',');
      if (i > 0) return MemoryImage(base64Decode(img.substring(i + 1)));
    }
    if (img.startsWith('http://') || img.startsWith('https://')) {
      return NetworkImage(img);
    }
    if (img.startsWith('/')) return NetworkImage('${DangoApi.I.baseUrl}$img');
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final next = AppContentScope.of(context).contentType;
    if (next != _ct) {
      _ct = next;
      _clear();
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _q.dispose();
    _focus.dispose();
    _removeOverlay();
    super.dispose();
  }

  void _onChanged() {
    setState(() {});
    _debounce?.cancel();
    final q = _q.text.trim();
    if (q.length < 2) {
      _clearResults();
      return;
    }
    _showOverlay();
    _debounce = Timer(const Duration(milliseconds: 400), () => _search(q));
  }

  void _clearResults() {
    _removeOverlay();
    if (mounted) {
      setState(() {
        _shows = const [];
        _works = const [];
        _loading = false;
      });
    }
  }

  void _clear() {
    _q.clear();
    _clearResults();
  }

  Future<void> _search(String q) async {
    if (!mounted) return;
    setState(() => _loading = true);
    _showOverlay();
    try {
      List<Show> shows = const [];
      List<AsmrWork> works = const [];
      switch (_ct) {
        case AppContentType.anime:
          shows = await DangoApi.I.search(q: q, limit: 6);
        case AppContentType.tv:
          shows = (await DangoApi.I.tvSearch(q: q)).take(6).toList();
        case AppContentType.asmr:
          final r = await DangoApi.I.asmrBrowse(q: q);
          works = r.shows.take(6).toList();
        case AppContentType.manga:
          final stored =
              await DangoApi.I.getPref('mangaPreferredProvider') ?? '';
          final r = await DangoApi.I.mangaSearch(q: q, provider: stored);
          shows = r.items.take(6).map((m) => m.toShow()).toList();
      }
      if (!mounted || q != _q.text.trim()) return;
      setState(() {
        _shows = shows;
        _works = works;
        _loading = false;
      });
      _overlay?.markNeedsBuild();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _shows = const [];
        _works = const [];
        _loading = false;
      });
      _overlay?.markNeedsBuild();
    }
  }

  void _scheduleRemove() {
    Future.delayed(const Duration(milliseconds: 150), () {
      if (!mounted || _focus.hasFocus) return;
      _removeOverlay();
    });
  }

  void _showOverlay() {
    if (_overlay != null) {
      _overlay!.markNeedsBuild();
      return;
    }
    _overlay = OverlayEntry(builder: _buildOverlay);
    Overlay.of(context).insert(_overlay!);
  }

  void _removeOverlay() {
    _overlay?.remove();
    _overlay = null;
  }

  void _openShow(Show s) {
    _focus.unfocus();
    _removeOverlay();
    if (s.type == 'manga') {
      final parsed = parseMangaKey(s.id);
      if (parsed == null) return;
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MangaInfoScreen(
            provider: parsed.provider,
            mangaId: parsed.id,
            seed: MangaSummary(
              id: parsed.id,
              provider: parsed.provider,
              title: s.name,
              cover: s.thumbnail ?? '',
              rawCover: s.thumbnail ?? '',
              status: s.status,
              year: s.year,
              description: s.description,
              genres: s.genres,
            ),
          ),
        ),
      );
      return;
    }
    final screen = (s.type == 'movie' || s.type == 'tv')
        ? TvDetailScreen(show: s)
        : AnimeDetailScreen(show: s);
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
  }

  void _openWork(AsmrWork w) {
    _focus.unfocus();
    _removeOverlay();
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => AsmrDetailScreen(work: w)));
  }

  Widget _buildOverlay(BuildContext context) {
    final box = _fieldKey.currentContext?.findRenderObject() as RenderBox?;
    final width = (box?.size.width ?? 360).clamp(300.0, 480.0);
    final scheme = Theme.of(context).colorScheme;
    final hasResults = _shows.isNotEmpty || _works.isNotEmpty;
    return CompositedTransformFollower(
      link: _link,
      targetAnchor: Alignment.bottomRight,
      followerAnchor: Alignment.topRight,
      offset: const Offset(0, 8),
      child: Align(
        alignment: Alignment.topRight,
        child: Material(
          elevation: 12,
          color: scheme.surfaceContainerLow,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: scheme.outlineVariant.withValues(alpha: 0.3),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: width,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Results for "${_q.text.trim()}"',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () {
                            _focus.unfocus();
                            _removeOverlay();
                            widget.onSeeAllSearch(_q.text.trim());
                          },
                          child: const Text('See all'),
                        ),
                      ],
                    ),
                  ),
                  if (_loading && !hasResults)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: CircularProgressIndicator(),
                    )
                  else if (!hasResults)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No results found.',
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    )
                  else
                    Flexible(
                      child: ListView(
                        shrinkWrap: true,
                        padding: const EdgeInsets.only(bottom: 8),
                        children: [
                          for (final s in _shows.take(6))
                            ListTile(
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: DangoImage(
                                  s.thumbnail,
                                  width: 40,
                                  height: 54,
                                  cacheWidth: 120,
                                ),
                              ),
                              title: Text(
                                s.displayTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                [
                                  s.type,
                                  if (s.year != null) '${s.year}',
                                ].whereType<String>().join(' • '),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => _openShow(s),
                            ),
                          for (final w in _works.take(6))
                            ListTile(
                              leading: ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: DangoImage(
                                  w.thumbnail,
                                  width: 40,
                                  height: 54,
                                  cacheWidth: 120,
                                ),
                              ),
                              title: Text(
                                w.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                w.rjCode,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onTap: () => _openWork(w),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final top = MediaQuery.viewPaddingOf(context).top;
    final bg = widget.scrolled
        ? scheme.surface.withValues(alpha: 0.92)
        : Colors.transparent;
    return MouseRegion(
      onEnter: (_) => widget.onHover(true),
      onExit: (_) => widget.onHover(false),
      child: AnimatedSlide(
        offset: widget.visible ? Offset.zero : const Offset(0, -1),
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          height: 72 + top,
          decoration: BoxDecoration(
            color: bg,
            border: Border(
              bottom: BorderSide(
                color: widget.scrolled
                    ? scheme.outlineVariant.withValues(alpha: 0.3)
                    : Colors.transparent,
              ),
            ),
          ),
          padding: EdgeInsets.fromLTRB(16, top, 16, 0),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Menu',
                onPressed: widget.onMenu,
                icon: const Icon(Icons.menu),
                color: Colors.white,
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white.withValues(alpha: 0.08),
                ),
              ),
              const SizedBox(width: 8),
              DangoLogo(
                height: 42,
                showWord:
                    MediaQuery.sizeOf(context).width >= Breakpoints.tablet,
              ),
              const Spacer(),
              if (MediaQuery.sizeOf(context).width >= Breakpoints.tablet)
                CompositedTransformTarget(
                  link: _link,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    width: (_focus.hasFocus || _q.text.isNotEmpty) ? 340 : 200,
                    child: SizedBox(
                      key: _fieldKey,
                      child: TextField(
                        controller: _q,
                        focusNode: _focus,
                        style: const TextStyle(color: Colors.white),
                        decoration: InputDecoration(
                          hintText: 'Search...',
                          hintStyle: const TextStyle(color: Colors.white54),
                          prefixIcon: const Icon(
                            Icons.search,
                            color: Colors.white70,
                            size: 20,
                          ),
                          suffixIcon: _q.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(
                                    Icons.close,
                                    size: 18,
                                    color: Colors.white70,
                                  ),
                                  onPressed: _clear,
                                )
                              : null,
                          isDense: true,
                          filled: true,
                          fillColor: Colors.white.withValues(
                            alpha: _focus.hasFocus ? 0.12 : 0.08,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(
                              color: Colors.white.withValues(alpha: 0.08),
                            ),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide(
                              color: scheme.primary.withValues(alpha: 0.6),
                            ),
                          ),
                        ),
                        onSubmitted: (_) {
                          _focus.unfocus();
                          _removeOverlay();
                          widget.onSeeAllSearch(_q.text.trim());
                        },
                      ),
                    ),
                  ),
                )
              else
                IconButton(
                  tooltip: 'Search',
                  onPressed: () => widget.onSeeAllSearch(''),
                  icon: const Icon(Icons.search, color: Colors.white),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.08),
                  ),
                ),
              const SizedBox(width: 8),
              if (_ct != AppContentType.asmr && _ct != AppContentType.manga)
                NotificationBell(contentType: _ct),
              if (MediaQuery.sizeOf(context).width >= Breakpoints.desktop) ...[
                const SizedBox(width: 8),
                Builder(
                  builder: (context) {
                    final img = _avatarImage();
                    return TextButton(
                      onPressed: widget.onOpenProfile,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.08),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(40, 48),
                        fixedSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          CircleAvatar(
                            radius: 14,
                            backgroundImage: img,
                            child: img == null
                                ? Text(
                                    ((_profile?.name.isNotEmpty == true
                                            ? _profile!.name[0]
                                            : '?'))
                                        .toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: Colors.white,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _profile?.name ?? 'Profile',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class DangoLogo extends StatefulWidget {
  final double height;
  final bool showWord;

  const DangoLogo({super.key, required this.height, this.showWord = true});

  @override
  State<DangoLogo> createState() => _DangoLogoState();
}

class _DangoLogoState extends State<DangoLogo> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final color = _hovered
        ? Colors.white
        : Theme.of(context).colorScheme.primary;
    final markHeight = widget.height * 0.92;
    final wordSize = widget.height * 0.68;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ColorFiltered(
            colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
            child: Image.asset('assets/logo.png', height: markHeight),
          ),
          if (widget.showWord) ...[
            SizedBox(width: widget.height * 0.18),
            Text(
              'dango',
              style: TextStyle(
                fontSize: wordSize,
                fontWeight: FontWeight.w700,
                color: color,
                letterSpacing: -0.03 * wordSize,
                height: 1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class AppDrawer extends StatelessWidget {
  final List<({String label, IconData icon, IconData selectedIcon})>
  destinations;
  final int index;
  final ValueChanged<int> onSelected;
  final VoidCallback onQuit;
  final VoidCallback? onOpenTrackers;
  final AppContentType contentType;
  final ValueChanged<AppContentType> onContentTypeChanged;

  const AppDrawer({
    super.key,
    required this.destinations,
    required this.index,
    required this.onSelected,
    required this.onQuit,
    required this.contentType,
    required this.onContentTypeChanged,
    this.onOpenTrackers,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // viewPadding survives when MediaQuery.padding has already been consumed.
    final topInset = MediaQuery.viewPaddingOf(context).top;
    return Drawer(
      width: 280,
      backgroundColor: scheme.surface,
      clipBehavior: Clip.none,
      child: SafeArea(
        minimum: EdgeInsets.only(top: topInset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 4, 12),
              child: Row(
                children: [
                  const DangoLogo(height: 50),
                  const Spacer(),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.chevron_left),
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: DropdownButtonFormField<AppContentType>(
                initialValue: contentType,
                decoration: const InputDecoration(
                  labelText: 'Browse',
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                    value: AppContentType.anime,
                    child: Text('Anime'),
                  ),
                  DropdownMenuItem(
                    value: AppContentType.manga,
                    child: Text('Manga'),
                  ),
                  DropdownMenuItem(
                    value: AppContentType.tv,
                    child: Text('TV & Movies'),
                  ),
                  DropdownMenuItem(
                    value: AppContentType.asmr,
                    child: Text('ASMR'),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) onContentTypeChanged(v);
                },
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (var i = 0; i < destinations.length; i++)
                    ListTile(
                      leading: Icon(
                        i == index
                            ? destinations[i].selectedIcon
                            : destinations[i].icon,
                        color: i == index ? scheme.primary : null,
                      ),
                      title: Text(
                        destinations[i].label,
                        style: TextStyle(
                          fontWeight: i == index
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: i == index
                              ? scheme.primary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                      selected: i == index,
                      selectedTileColor: scheme.primary.withValues(alpha: 0.1),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        onSelected(i);
                      },
                    ),
                  if (onOpenTrackers != null)
                    ListTile(
                      leading: const Icon(Icons.swap_horiz),
                      title: Text(
                        'Trackers',
                        style: TextStyle(
                          fontWeight: FontWeight.w500,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                      ),
                      onTap: () {
                        Navigator.of(context).pop();
                        onOpenTrackers!();
                      },
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.power_settings_new),
              title: const Text('Quit'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              onTap: () {
                Navigator.of(context).pop();
                onQuit();
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: FutureBuilder<String>(
                future: UpdateService.currentVersion(),
                builder: (_, snap) => Row(
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: const BoxDecoration(
                        color: Color(0xFF10B981),
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      snap.hasData ? 'v${snap.data}' : '',
                      style: TextStyle(
                        fontSize: 15,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
