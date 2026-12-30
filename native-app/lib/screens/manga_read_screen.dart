import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/discord_presence.dart';
import '../core/models.dart';
import '../core/page_presence.dart';
import '../widgets/common.dart';

class MangaReadScreen extends StatefulWidget {
  final String provider;
  final String libraryId;
  final String mangaTitle;
  final String cover;
  final String? altTitle;
  final String? contentRating;
  final List<MangaChapter> chapters;
  final MangaChapter chapter;
  final int initialPage;

  const MangaReadScreen({
    super.key,
    required this.provider,
    required this.libraryId,
    required this.mangaTitle,
    required this.cover,
    this.altTitle,
    this.contentRating,
    required this.chapters,
    required this.chapter,
    this.initialPage = 0,
  });

  @override
  State<MangaReadScreen> createState() => _MangaReadScreenState();
}

class _MangaReadScreenState extends State<MangaReadScreen> {
  late MangaChapter chapter;
  List<String> pages = const [];
  bool loading = true;
  String? error;

  String direction = 'vertical';
  String layout = 'single';
  int dim = 0;
  bool greyscale = false;
  bool preloadAll = false;

  int pageIndex = 0;
  PageController? _pageController;
  final _stripScroll = ScrollController();
  final _focusNode = FocusNode();
  List<GlobalKey> _stripKeys = const [];
  bool _measuring = false;
  bool _zoomed = false;

  bool chromeVisible = true;
  Timer? _chromeTimer;
  Timer? _saveTimer;
  Timer? _checkpointTimer;
  Timer? _presenceTimer;
  late final String _presenceSession =
      'manga-${DateTime.now().millisecondsSinceEpoch}-${math.Random().nextInt(0x7fffffff)}';
  DateTime? _lastChromeTouch;
  DateTime? _lastWheelNav;
  bool _dirty = false;
  bool _rulesLoaded = false;
  bool _immersive = false;
  bool _windowFullscreen = false;

  bool get _isStrip => direction == 'vertical';
  bool get _rtl => direction == 'rtl';
  bool get _isDouble => !_isStrip && layout == 'double' && pages.length > 1;
  int get _spreadCount => _isDouble ? (pages.length + 1) ~/ 2 : pages.length;
  int get _currentSpread => _isDouble ? pageIndex ~/ 2 : pageIndex;

  int get _displayPage {
    if (pages.isEmpty) return 0;
    if (_isStrip) return pageIndex + 1;
    if (_isDouble) return math.min(pageIndex + 2, pages.length);
    return math.min(pageIndex + 1, pages.length);
  }

  int get _chapterIdx => widget.chapters.indexWhere((c) => c.id == chapter.id);

  MangaChapter? get _prevChapter {
    final i = _chapterIdx;
    if (i <= 0) return null;
    for (final c in widget.chapters.sublist(0, i).reversed) {
      if (!c.isExternal) return c;
    }
    return null;
  }

  MangaChapter? get _nextChapter {
    final i = _chapterIdx;
    if (i < 0 || i >= widget.chapters.length - 1) return null;
    for (final c in widget.chapters.sublist(i + 1)) {
      if (!c.isExternal) return c;
    }
    return null;
  }

  ColorFilter? get _imgFilter {
    if (dim == 0 && !greyscale) return null;
    final b = 1 - dim / 100;
    if (!greyscale) {
      return ColorFilter.matrix([
        b,
        0,
        0,
        0,
        0,
        0,
        b,
        0,
        0,
        0,
        0,
        0,
        b,
        0,
        0,
        0,
        0,
        0,
        1,
        0,
      ]);
    }
    final m = <double>[
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0.2126,
      0.7152,
      0.0722,
      0,
      0,
      0,
      0,
      0,
      1,
      0,
    ];
    for (final row in [0, 5, 10]) {
      for (var j = 0; j < 3; j++) {
        m[row + j] *= b;
      }
    }
    return ColorFilter.matrix(m);
  }

  @override
  void initState() {
    super.initState();
    chapter = widget.chapter;
    unawaited(WakelockPlus.enable().catchError((_) {}));
    _checkpointTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_dirty && mounted) _flushSave();
    });
    _init();
  }

  Future<void> _init() async {
    try {
      final results = await Future.wait<dynamic>([
        DangoApi.I.getPref('mangaDirection'),
        DangoApi.I.getPref('mangaPageLayout'),
        DangoApi.I.getPref('mangaDimPages'),
        DangoApi.I.getPref('mangaGreyscale'),
        DangoApi.I.getPref('mangaPreloadAll'),
      ]);
      if (!mounted) return;
      final dir = results[0] as String?;
      final lay = results[1] as String?;
      final dimV = int.tryParse(results[2] as String? ?? '');
      setState(() {
        direction = (dir == 'ltr' || dir == 'rtl' || dir == 'vertical')
            ? dir!
            : 'vertical';
        layout = lay == 'double' ? 'double' : 'single';
        dim = (dimV != null && dimV > 0) ? dimV.clamp(0, 60) : 0;
        greyscale = results[3] == '1';
        preloadAll = results[4] == '1';
      });
    } catch (_) {}
    if (!mounted) return;
    _restartChromeTimer();
    await _loadPages(startPage: widget.initialPage);
  }

  @override
  void dispose() {
    _chromeTimer?.cancel();
    _saveTimer?.cancel();
    _checkpointTimer?.cancel();
    _presenceTimer?.cancel();
    _flushSave();
    DangoApi.I.discordClearPresence(_presenceSession).catchError((_) {});
    unawaited(DiscordPresence.I.clear());
    PagePresence.I.refresh();
    _pageController?.dispose();
    _stripScroll.dispose();
    _focusNode.dispose();
    unawaited(WakelockPlus.disable().catchError((_) {}));
    if (_immersive) {
      unawaited(
        SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: SystemUiOverlay.values,
        ),
      );
    }
    if (_windowFullscreen) {
      WindowManager.instance.getCurrent()?.isFullScreen = false;
    }
    super.dispose();
  }

  void _setupPageController(int startPage) {
    _pageController?.dispose();
    var start = startPage.clamp(0, pages.isEmpty ? 0 : pages.length - 1);
    if (_isDouble) start = start - (start % 2);
    final spread = _isDouble ? start ~/ 2 : start;
    _pageController = PageController(
      initialPage: spread.clamp(0, math.max(0, _spreadCount - 1)),
    );
    pageIndex = start;
  }

  Future<void> _loadPages({int startPage = 0}) async {
    final ch = chapter;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      if (!_rulesLoaded) {
        _rulesLoaded = true;
        try {
          await DangoApi.I.providers(kind: 'manga');
        } catch (_) {}
      }
      final provider = ch.provider.isNotEmpty ? ch.provider : widget.provider;
      final raw = await DangoApi.I.mangaPages(provider, ch.id);
      if (!mounted || ch.id != chapter.id) return;
      final urls = raw
          .map((u) => DangoApi.I.mangaPageSrc(provider, u))
          .toList();
      setState(() {
        pages = urls;
        _stripKeys = List.generate(urls.length, (_) => GlobalKey());
        _dirty = false;
        _setupPageController(startPage);
        loading = false;
      });
      _sendPresence();
      if (_isStrip && startPage > 0 && urls.isNotEmpty) {
        _scrollStripTo(startPage.clamp(0, urls.length - 1));
      }
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        final ok = await promptProviderAuth(
          context,
          providerId: e.provider ?? widget.provider,
        );
        if (ok && mounted) {
          _loadPages(startPage: startPage);
          return;
        }
      }
      if (!mounted) return;
      setState(() {
        error = e.message;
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

  void _scrollStripTo(int page) {
    final target = page.clamp(0, pages.length - 1);
    for (final delay in [150, 600]) {
      Future.delayed(Duration(milliseconds: delay), () {
        if (!mounted || !_isStrip || target >= _stripKeys.length) return;
        final ctx = _stripKeys[target].currentContext;
        if (ctx == null || !ctx.mounted) return;
        try {
          Scrollable.ensureVisible(ctx, duration: Duration.zero, alignment: 0);
        } catch (_) {}
      });
    }
  }

  Future<void> _openChapter(MangaChapter ch) async {
    await _flushSave();
    if (!mounted) return;
    setState(() => chapter = ch);
    await _loadPages(startPage: 0);
    if (mounted) _restartChromeTimer();
  }

  void _reportProgress() {
    if (pages.isEmpty) return;
    _dirty = true;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 800), _flushSave);
  }

  Future<void> _flushSave() async {
    if (!_dirty || pages.isEmpty || !mounted) return;
    _dirty = false;
    try {
      await DangoApi.I.mangaSaveProgress(
        libraryId: widget.libraryId,
        chapterId: chapter.id,
        chapterNumber: chapter.number,
        page: _displayPage,
        pageCount: pages.length,
        title: widget.mangaTitle,
        cover: widget.cover,
        provider: widget.provider,
        altTitle: widget.altTitle,
        contentRating: widget.contentRating,
      );
    } catch (_) {}
  }

  void _sendPresence() {
    _presenceTimer?.cancel();
    final rating = (widget.contentRating ?? '').toLowerCase();
    final isAdult = rating == 'erotica' || rating == 'pornographic';
    final chapterLabel = 'Chapter ${chapter.number}';
    final thumbs = widget.cover.isEmpty ? const <String>[] : [widget.cover];
    void send() {
      unawaited(
        DiscordPresence.I.update(
          title: widget.mangaTitle,
          state: 'Reading $chapterLabel',
          isListening: false,
          isPlaying: true,
          image: widget.cover,
          thumbnails: thumbs,
          isAdult: isAdult,
        ),
      );
      DangoApi.I
          .discordMangaPresence(
            title: widget.mangaTitle,
            chapterLabel: chapterLabel,
            isPlaying: true,
            thumbnail: widget.cover,
            thumbnails: thumbs,
            isAdult: isAdult,
            sessionId: _presenceSession,
          )
          .catchError((_) {});
    }

    send();
    _presenceTimer = Timer.periodic(const Duration(seconds: 60), (_) => send());
  }

  void _restartChromeTimer() {
    _chromeTimer?.cancel();
    _chromeTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && chromeVisible) setState(() => chromeVisible = false);
    });
  }

  void _showChrome() {
    final now = DateTime.now();
    if (chromeVisible &&
        _lastChromeTouch != null &&
        now.difference(_lastChromeTouch!) < const Duration(milliseconds: 400)) {
      return;
    }
    _lastChromeTouch = now;
    if (!chromeVisible && mounted) {
      setState(() => chromeVisible = true);
    }
    _restartChromeTimer();
  }

  void _hideChrome() {
    _chromeTimer?.cancel();
    if (chromeVisible && mounted) setState(() => chromeVisible = false);
  }

  void _toggleChrome() {
    if (chromeVisible) {
      _hideChrome();
    } else {
      _showChrome();
    }
  }

  Future<void> _toggleFullscreen() async {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.desktop;
    if (wide) {
      WindowManager.instance.getCurrent()?.isFullScreen = !_windowFullscreen;
      _windowFullscreen = !_windowFullscreen;
    } else {
      final next = !_immersive;
      await SystemChrome.setEnabledSystemUIMode(
        next ? SystemUiMode.immersiveSticky : SystemUiMode.manual,
        overlays: next ? null : SystemUiOverlay.values,
      );
      _immersive = next;
    }
    if (mounted) {
      setState(() {});
      _showChrome();
    }
  }

  void _goSpread(int spread) {
    if (spread < 0) {
      final prev = _prevChapter;
      if (prev != null) _openChapter(prev);
      return;
    }
    if (spread >= _spreadCount) {
      final next = _nextChapter;
      if (next != null) _openChapter(next);
      return;
    }
    final c = _pageController;
    if (c != null && c.hasClients) {
      c.animateToPage(
        spread,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOut,
      );
    } else {
      c?.jumpToPage(spread);
    }
  }

  void _nextPage() {
    if (_isStrip) {
      _seekStripPage(pageIndex + 1);
    } else {
      _goSpread(_currentSpread + 1);
    }
  }

  void _prevPage() {
    if (_isStrip) {
      _seekStripPage(pageIndex - 1);
    } else {
      _goSpread(_currentSpread - 1);
    }
  }

  void _seekStripPage(int page) {
    if (pages.isEmpty) return;
    if (page < 0) {
      final prev = _prevChapter;
      if (prev != null) _openChapter(prev);
      return;
    }
    if (page >= pages.length) {
      final next = _nextChapter;
      if (next != null) _openChapter(next);
      return;
    }
    final ctx = _stripKeys[page].currentContext;
    if (ctx != null) {
      try {
        Scrollable.ensureVisible(
          ctx,
          duration: const Duration(milliseconds: 200),
          alignment: 0,
        );
        return;
      } catch (_) {}
    }
    if (_stripScroll.hasClients) {
      final f = pages.length <= 1 ? 0.0 : page / (pages.length - 1);
      _stripScroll.jumpTo(_stripScroll.position.maxScrollExtent * f);
    }
  }

  void _seekFraction(double f) {
    if (pages.isEmpty) return;
    final frac = f.clamp(0.0, 1.0);
    if (_isStrip) {
      if (_stripScroll.hasClients) {
        final target = frac * _stripScroll.position.maxScrollExtent;
        _stripScroll.animateTo(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
      }
      return;
    }
    final spread = (frac * math.max(0, _spreadCount - 1)).round();
    _goSpread(spread);
  }

  void _onStripScroll() {
    if (_measuring || !mounted) return;
    _measuring = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measuring = false;
      if (!mounted || !_isStrip || pages.isEmpty) return;
      final threshold = MediaQuery.sizeOf(context).height * 0.3;
      var cur = -1;
      var measurable = 0;
      for (var i = 0; i < _stripKeys.length; i++) {
        final ctx = _stripKeys[i].currentContext;
        if (ctx == null) continue;
        final box = ctx.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize || box.size.height <= 4) continue;
        measurable++;
        if (box.localToGlobal(Offset.zero).dy <= threshold) {
          cur = i;
        } else {
          break;
        }
      }
      if (cur < 0 || measurable < math.min(3, pages.length)) return;
      if (cur != pageIndex) {
        setState(() => pageIndex = cur);
        _hideChrome();
        _reportProgress();
      }
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    void next() => _rtl ? _prevPage() : _nextPage();
    void prev() => _rtl ? _nextPage() : _prevPage();
    if (key == LogicalKeyboardKey.arrowRight) {
      _showChrome();
      next();
    } else if (key == LogicalKeyboardKey.arrowLeft) {
      _showChrome();
      prev();
    } else if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.pageDown) {
      _showChrome();
      next();
    } else if (key == LogicalKeyboardKey.pageUp) {
      _showChrome();
      prev();
    } else if (key == LogicalKeyboardKey.home) {
      _showChrome();
      if (_isStrip) {
        _seekStripPage(0);
      } else {
        _goSpread(0);
      }
    } else if (key == LogicalKeyboardKey.end) {
      _showChrome();
      if (_isStrip) {
        _seekStripPage(pages.length - 1);
      } else {
        _goSpread(_spreadCount - 1);
      }
    } else if (key == LogicalKeyboardKey.escape) {
      if (_windowFullscreen || _immersive) {
        _toggleFullscreen();
      } else {
        Navigator.of(context).pop();
      }
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _savePref(String key, String value) async {
    try {
      await DangoApi.I.setPref(key, value);
    } catch (_) {}
  }

  void _applyDirection(String v) {
    if (v == direction) return;
    final wasStrip = _isStrip;
    setState(() => direction = v);
    _savePref('mangaDirection', v);
    if (wasStrip && !_isStrip) {
      _setupPageController(pageIndex);
    } else if (!wasStrip && _isStrip) {
      setState(() {});
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollStripTo(pageIndex),
      );
    } else {
      setState(() {});
    }
  }

  void _applyLayout(String v) {
    if (v == layout) return;
    setState(() => layout = v);
    _savePref('mangaPageLayout', v);
    if (!_isStrip) _setupPageController(pageIndex);
  }

  Widget _pageImage(String url, {bool zoomable = false}) {
    return LayoutBuilder(
      builder: (context, c) {
        final dpr = MediaQuery.devicePixelRatioOf(context);
        final cacheW = (c.maxWidth * dpr).round().clamp(200, 2400);
        final img = DangoImage(
          url,
          key: ValueKey(url),
          width: c.maxWidth,
          height: c.maxHeight,
          fit: BoxFit.contain,
          cacheWidth: cacheW,
          placeholderIcon: Icons.image_outlined,
        );
        if (!zoomable) return img;
        return InteractiveViewer(
          minScale: 1,
          maxScale: 3,
          panEnabled: _zoomed,
          onInteractionUpdate: (d) {
            final z = d.scale > 1.01;
            if (z != _zoomed && mounted) setState(() => _zoomed = z);
          },
          onInteractionEnd: (_) {
            if (_zoomed && mounted) setState(() => _zoomed = false);
          },
          child: img,
        );
      },
    );
  }

  Widget _spreadItem(int spread) {
    final first = spread * 2;
    final second = first + 1;
    final filter = _imgFilter;
    Widget img(int i) {
      final w = _pageImage(pages[i], zoomable: false);
      return Expanded(
        child: filter == null
            ? w
            : ColorFiltered(colorFilter: filter, child: w),
      );
    }

    if (second >= pages.length) {
      final w = img(first);
      return w;
    }
    final pair = _rtl ? [img(second), img(first)] : [img(first), img(second)];
    return Row(children: pair);
  }

  Widget _singleItem(int index) {
    final filter = _imgFilter;
    final w = _pageImage(pages[index], zoomable: true);
    return filter == null ? w : ColorFiltered(colorFilter: filter, child: w);
  }

  Widget _tapChevron(IconData icon) {
    return AnimatedOpacity(
      opacity: chromeVisible ? 1 : 0,
      duration: const Duration(milliseconds: 200),
      child: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.black.withValues(alpha: 0.55),
          border: Border.all(color: Colors.white24),
        ),
        child: Icon(icon, size: 20, color: Colors.white),
      ),
    );
  }

  Widget _pageModeBody() {
    return Stack(
      children: [
        PageView.builder(
          key: ValueKey('pv-${chapter.id}-$direction-$layout'),
          controller: _pageController,
          reverse: _rtl,
          itemCount: _spreadCount,
          onPageChanged: (i) {
            if (!mounted) return;
            setState(() => pageIndex = _isDouble ? i * 2 : i);
            _zoomed = false;
            _hideChrome();
            _reportProgress();
          },
          itemBuilder: (_, i) => _isDouble ? _spreadItem(i) : _singleItem(i),
        ),
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: _toggleChrome,
            onLongPress: _showChrome,
            child: const SizedBox.expand(),
          ),
        ),
        Positioned(
          left: 0,
          top: 0,
          bottom: 0,
          width: MediaQuery.sizeOf(context).width * 0.28,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => _rtl ? _nextPage() : _prevPage(),
            child: Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: IgnorePointer(
                  child: _tapChevron(
                    _rtl ? Icons.chevron_right : Icons.chevron_left,
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          right: 0,
          top: 0,
          bottom: 0,
          width: MediaQuery.sizeOf(context).width * 0.28,
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => _rtl ? _prevPage() : _nextPage(),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 12),
                child: IgnorePointer(
                  child: _tapChevron(
                    _rtl ? Icons.chevron_left : Icons.chevron_right,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _stripModeBody() {
    final filter = _imgFilter;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cacheW = (MediaQuery.sizeOf(context).width * dpr).round().clamp(
      200,
      2400,
    );
    return LayoutBuilder(
      builder: (context, c) {
        final w = math.min(c.maxWidth, 900.0);
        return Center(
          child: SizedBox(
            width: w,
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n is ScrollUpdateNotification ||
                    n is ScrollEndNotification) {
                  _onStripScroll();
                }
                return false;
              },
              child: Stack(
                children: [
                  ListView.builder(
                    controller: _stripScroll,
                    scrollCacheExtent: ScrollCacheExtent.pixels(
                      preloadAll ? 20000 : 800,
                    ),
                    itemCount: pages.length,
                    itemBuilder: (_, i) {
                      final img = DangoImage(
                        pages[i],
                        key: ValueKey(pages[i]),
                        width: w,
                        fit: BoxFit.fitWidth,
                        cacheWidth: cacheW,
                        placeholderIcon: Icons.image_outlined,
                      );
                      return Container(
                        key: _stripKeys[i],
                        child: filter == null
                            ? img
                            : ColorFiltered(colorFilter: filter, child: img),
                      );
                    },
                  ),
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTap: _toggleChrome,
                      onLongPress: _showChrome,
                      child: const SizedBox.expand(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _chromeBar({required bool top, required Widget child}) {
    final vp = MediaQuery.viewPaddingOf(context);
    final bar = Container(
      color: Colors.black.withValues(alpha: 0.55),
      child: Padding(
        padding: EdgeInsets.only(
          top: top ? vp.top + 4 : 4,
          bottom: top ? 4 : vp.bottom + 4,
          left: vp.left + 4,
          right: vp.right + 4,
        ),
        child: child,
      ),
    );
    return Positioned(
      top: top ? 0 : null,
      bottom: top ? null : 0,
      left: 0,
      right: 0,
      child: AnimatedOpacity(
        opacity: chromeVisible ? 1 : 0,
        duration: const Duration(milliseconds: 200),
        child: IgnorePointer(ignoring: !chromeVisible, child: bar),
      ),
    );
  }

  Widget _iconBtn(IconData icon, String tip, VoidCallback? onPressed) {
    return IconButton(
      icon: Icon(icon, color: Colors.white),
      tooltip: tip,
      onPressed: onPressed,
    );
  }

  Widget _topBar() {
    final counter = pages.isEmpty
        ? ''
        : _isDouble && !_isStrip
        ? '${pageIndex + 1}–${math.min(pageIndex + 2, pages.length)} / ${pages.length}'
        : '$_displayPage / ${pages.length}';
    return _chromeBar(
      top: true,
      child: Row(
        children: [
          _iconBtn(Icons.arrow_back, 'Back', () => Navigator.of(context).pop()),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.mangaTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Ch. ${chapter.number}${counter.isEmpty ? '' : ' · $counter'}',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.75),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          _iconBtn(Icons.list, 'Chapters', _showChapters),
          _iconBtn(Icons.settings, 'Reader settings', _showSettings),
          _iconBtn(
            (_windowFullscreen || _immersive)
                ? Icons.fullscreen_exit
                : Icons.fullscreen,
            'Fullscreen',
            _toggleFullscreen,
          ),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final frac = pages.isEmpty
        ? 0.0
        : _isStrip
        ? (pageIndex + 1) / pages.length
        : ((_currentSpread + 1) / _spreadCount).clamp(0.0, 1.0);
    return _chromeBar(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, c) {
              return GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTapDown: (d) {
                  if (c.maxWidth > 0) {
                    _seekFraction(d.localPosition.dx / c.maxWidth);
                  }
                },
                child: SizedBox(
                  height: 18,
                  child: Stack(
                    children: [
                      Container(
                        margin: const EdgeInsets.symmetric(vertical: 7),
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.white24,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: frac.clamp(0.0, 1.0),
                        child: Container(
                          margin: const EdgeInsets.symmetric(vertical: 7),
                          height: 4,
                          decoration: BoxDecoration(
                            color: Theme.of(context).colorScheme.primary,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
          Row(
            children: [
              _iconBtn(
                Icons.skip_previous,
                'Previous chapter',
                _prevChapter == null ? null : () => _openChapter(_prevChapter!),
              ),
              _iconBtn(
                _rtl ? Icons.chevron_right : Icons.chevron_left,
                'Previous page',
                _handlePrevPage,
              ),
              Expanded(
                child: Text(
                  pages.isEmpty ? '' : '$_displayPage / ${pages.length}',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.85)),
                ),
              ),
              _iconBtn(
                _rtl ? Icons.chevron_left : Icons.chevron_right,
                'Next page',
                _handleNextPage,
              ),
              _iconBtn(
                Icons.skip_next,
                'Next chapter',
                _nextChapter == null ? null : () => _openChapter(_nextChapter!),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _handlePrevPage() => _rtl ? _nextPage() : _prevPage();
  void _handleNextPage() => _rtl ? _prevPage() : _nextPage();

  Widget _seg<T>(
    T value,
    List<ButtonSegment<T>> segments,
    ValueChanged<T> onChanged,
  ) {
    return SegmentedButton<T>(
      showSelectedIcon: false,
      segments: segments,
      selected: {value},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }

  Future<void> _showSettings() async {
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.tablet;
    Widget content(BuildContext ctx, StateSetter setSheet) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Reader settings',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const Text('Reading direction'),
            const SizedBox(height: 6),
            _seg<String>(
              direction,
              const [
                ButtonSegment(value: 'ltr', label: Text('Left to right')),
                ButtonSegment(value: 'rtl', label: Text('Right to left')),
                ButtonSegment(value: 'vertical', label: Text('Strip')),
              ],
              (v) {
                _applyDirection(v);
                setSheet(() {});
              },
            ),
            const SizedBox(height: 16),
            const Text('Page layout'),
            const SizedBox(height: 6),
            _seg<String>(
              layout,
              [
                const ButtonSegment(value: 'single', label: Text('Single')),
                ButtonSegment(
                  value: 'double',
                  label: const Text('Double'),
                  enabled: !_isStrip,
                ),
              ],
              (v) {
                _applyLayout(v);
                setSheet(() {});
              },
            ),
            const SizedBox(height: 16),
            Text('Dim pages - $dim%'),
            Slider(
              value: dim.toDouble(),
              min: 0,
              max: 60,
              divisions: 60,
              onChanged: (v) {
                setState(() => dim = v.round());
                _savePref('mangaDimPages', '${v.round()}');
                setSheet(() {});
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Greyscale pages'),
              value: greyscale,
              onChanged: (v) {
                setState(() => greyscale = v);
                _savePref('mangaGreyscale', v ? '1' : '0');
                setSheet(() {});
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Preload all pages (Strip)'),
              value: preloadAll,
              onChanged: (v) {
                setState(() => preloadAll = v);
                _savePref('mangaPreloadAll', v ? '1' : '0');
                setSheet(() {});
              },
            ),
          ],
        ),
      );
    }

    if (wide) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: StatefulBuilder(builder: content),
          ),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (ctx) => StatefulBuilder(builder: content),
      );
    }
    _showChrome();
  }

  Future<void> _showChapters() async {
    final qc = TextEditingController();
    var query = '';
    var asc = true;
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.tablet;

    Widget content(BuildContext ctx, StateSetter setSheet) {
      final scheme = Theme.of(ctx).colorScheme;
      final q = query.trim().toLowerCase();
      var list = widget.chapters
          .where(
            (c) =>
                q.isEmpty ||
                '${c.number} ${c.title ?? ''} ${c.group ?? ''}'
                    .toLowerCase()
                    .contains(q),
          )
          .toList();
      if (!asc) list = list.reversed.toList();
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Chapters',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: asc ? 'Newest first' : 'Oldest first',
                  icon: Icon(asc ? Icons.arrow_downward : Icons.arrow_upward),
                  onPressed: () => setSheet(() => asc = !asc),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(ctx).pop(),
                ),
              ],
            ),
            TextField(
              controller: qc,
              decoration: const InputDecoration(
                hintText: 'Search chapters...',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setSheet(() => query = v),
            ),
            const SizedBox(height: 8),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: list.length,
                itemBuilder: (_, i) {
                  final ch = list[i];
                  final active = ch.id == chapter.id;
                  return ListTile(
                    leading: Icon(
                      ch.isExternal
                          ? Icons.open_in_new
                          : active
                          ? Icons.bookmark
                          : Icons.menu_book_outlined,
                      color: active ? scheme.primary : null,
                    ),
                    title: Text(ch.label),
                    subtitle: ch.group?.isNotEmpty == true
                        ? Text(ch.group!)
                        : null,
                    selected: active,
                    onTap: () async {
                      Navigator.of(ctx).pop();
                      if (ch.isExternal) {
                        final uri = Uri.tryParse(ch.externalUrl!);
                        if (uri != null) {
                          await launchUrl(
                            uri,
                            mode: LaunchMode.externalApplication,
                          );
                        }
                        return;
                      }
                      if (ch.id != chapter.id) _openChapter(ch);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      );
    }

    if (wide) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
            child: StatefulBuilder(builder: content),
          ),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (ctx) => FractionallySizedBox(
          heightFactor: 0.85,
          child: StatefulBuilder(builder: content),
        ),
      );
    }
    qc.dispose();
    _showChrome();
  }

  @override
  Widget build(BuildContext context) {
    final body = pages.isEmpty
        ? Center(
            child: loading
                ? const CircularProgressIndicator()
                : error != null
                ? ErrorRetry(
                    error!,
                    onRetry: () => _loadPages(startPage: pageIndex),
                  )
                : const Text(
                    'No pages found for this chapter.',
                    style: TextStyle(color: Colors.white70),
                  ),
          )
        : _isStrip
        ? _stripModeBody()
        : _pageModeBody();
    return Scaffold(
      backgroundColor: Colors.black,
      body: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _onKey,
        child: Listener(
          onPointerMove: (e) {
            if (e.kind == PointerDeviceKind.mouse) _showChrome();
          },
          onPointerSignal: (e) {
            if (_isStrip || e is! PointerScrollEvent) return;
            if (e.scrollDelta.dy == 0) return;
            final now = DateTime.now();
            if (_lastWheelNav != null &&
                now.difference(_lastWheelNav!) <
                    const Duration(milliseconds: 250)) {
              return;
            }
            _lastWheelNav = now;
            _showChrome();
            if (e.scrollDelta.dy > 0) {
              _nextPage();
            } else {
              _prevPage();
            }
          },
          child: Stack(
            children: [
              Positioned.fill(child: body),
              if (pages.isNotEmpty) _topBar(),
              if (pages.isNotEmpty) _bottomBar(),
            ],
          ),
        ),
      ),
    );
  }
}
