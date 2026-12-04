import 'dart:async';
import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../screens/anime_detail_screen.dart';
import '../screens/asmr_detail_screen.dart';
import '../screens/tv_detail_screen.dart';

class DangoImage extends StatefulWidget {
  final String? url;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? cacheWidth;
  final IconData placeholderIcon;

  const DangoImage(
    this.url, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.placeholderIcon = Icons.movie_outlined,
  });

  @override
  State<DangoImage> createState() => _DangoImageState();
}

class _DangoImageState extends State<DangoImage> {
  static final _ready = <String, File>{};
  static final _inflight = <String, Future<File?>>{};
  static String? _dir;
  static Future<void>? _pruneFuture;
  static const _maxCacheBytes = 300 * 1024 * 1024;
  static const _maxCacheAge = Duration(days: 30);

  File? _file;
  String _resolved = '';

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(DangoImage old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) _sync();
  }

  void _sync() {
    _resolved = DangoApi.I.imageUrl(widget.url);
    if (_resolved.isEmpty) {
      _file = null;
      return;
    }
    final hit = _ready[_resolved];
    if (hit != null) {
      _file = hit;
      return;
    }
    _file = null;
    final resolved = _resolved;
    _inflight[resolved] ??= _fetch(resolved);
    _inflight[resolved]!.then((f) {
      _inflight.remove(resolved);
      if (f != null) _ready[resolved] = f;
      if (!mounted || resolved != _resolved || f == null) return;
      setState(() => _file = f);
    });
  }

  static String _key(String s) {
    var h = 0xcbf29ce484222325;
    for (final c in s.codeUnits) {
      h ^= c;
      h = (h * 0x100000001b3) & 0xFFFFFFFFFFFFFFFF;
    }
    return h.toRadixString(16).padLeft(16, '0');
  }

  static Future<File?> _fetch(String resolved) async {
    try {
      _dir ??= p.join(
        (await getApplicationSupportDirectory()).path,
        'dango_img',
      );
      final dir = Directory(_dir!);
      await dir.create(recursive: true);
      final file = File(p.join(_dir!, _key(resolved)));
      if (await file.exists() && await file.length() > 0) {
        file.setLastModified(DateTime.now()).ignore();
        return file;
      }
      final res = await http
          .get(Uri.parse(resolved), headers: DangoApi.I.authHeaders)
          .timeout(const Duration(seconds: 20));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(res.bodyBytes, flush: true);
      await tmp.rename(file.path);
      _pruneFuture ??= _prune(dir).whenComplete(() => _pruneFuture = null);
      return file;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _prune(Directory dir) async {
    try {
      if (!await dir.exists()) return;
      final now = DateTime.now();
      final entries = <(File, FileStat)>[];
      var total = 0;
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File || e.path.endsWith('.tmp')) continue;
        final stat = await e.stat();
        if (now.difference(stat.modified) > _maxCacheAge) {
          await e.delete().catchError((_) => e);
          continue;
        }
        total += stat.size;
        entries.add((e, stat));
      }
      if (total <= _maxCacheBytes) return;
      entries.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      for (final (file, stat) in entries) {
        if (total <= _maxCacheBytes) break;
        await file.delete().catchError((_) => file);
        total -= stat.size;
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_resolved.isEmpty) return _placeholder(context);
    final file = _file;
    if (file != null) {
      return Image.file(
        file,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        cacheWidth: widget.cacheWidth,
        filterQuality: FilterQuality.medium,
        frameBuilder: _fade,
        errorBuilder: (_, _, _) => _network(context),
      );
    }
    return _network(context);
  }

  Widget _fade(BuildContext context, Widget child, int? frame, bool wasSync) {
    if (wasSync || frame == null) return child;
    return TweenAnimationBuilder<double>(
      key: ValueKey(_resolved),
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      builder: (context, v, c) => Opacity(opacity: v, child: c),
      child: child,
    );
  }

  Widget _network(BuildContext context) => Image.network(
    _resolved,
    width: widget.width,
    height: widget.height,
    fit: widget.fit,
    cacheWidth: widget.cacheWidth,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
    headers: DangoApi.I.authHeaders,
    frameBuilder: _fade,
    loadingBuilder: (context, child, progress) =>
        progress == null ? child : _placeholder(context),
    errorBuilder: (_, _, _) => _placeholder(context),
  );

  Widget _placeholder(BuildContext context) => SizedBox(
    width: widget.width,
    height: widget.height,
    child: ColoredBox(
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: Center(
        child: Icon(
          widget.placeholderIcon,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    ),
  );
}

class _CardRemoveBtn extends StatefulWidget {
  final VoidCallback onTap;
  const _CardRemoveBtn(this.onTap);
  @override
  State<_CardRemoveBtn> createState() => _CardRemoveBtnState();
}

class _CardRemoveBtnState extends State<_CardRemoveBtn> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    cursor: SystemMouseCursors.click,
    child: GestureDetector(
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: _hover ? const Color(0xE6D32F2F) : const Color(0x99000000),
          shape: BoxShape.circle,
          border: Border.all(
            color: _hover
                ? const Color(0xE6D32F2F)
                : Colors.white.withValues(alpha: 0.2),
          ),
        ),
        transform: Matrix4.diagonal3Values(
          _hover ? 1.08 : 1.0,
          _hover ? 1.08 : 1.0,
          1.0,
        ),
        transformAlignment: Alignment.center,
        child: const Icon(Icons.close, size: 14, color: Colors.white),
      ),
    ),
  );
}

class ShowCard extends StatefulWidget {
  final Show show;
  final String? badge;
  final String? progressLabel;
  final double? progress;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final int animationIndex;

  const ShowCard(
    this.show, {
    super.key,
    this.badge,
    this.progressLabel,
    this.progress,
    this.onTap,
    this.onRemove,
    this.animationIndex = 0,
  });

  @override
  State<ShowCard> createState() => _ShowCardState();
}

class _ShowCardState extends State<ShowCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    final show = widget.show;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap:
            widget.onTap ??
            () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => (show.type == 'movie' || show.type == 'tv')
                    ? TvDetailScreen(show: show)
                    : AnimeDetailScreen(show: show),
              ),
            ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      DangoImage(show.thumbnail, cacheWidth: wide ? 400 : 300),
                      if (widget.badge != null)
                        Positioned(
                          left: 6,
                          bottom: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              widget.badge!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: scheme.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      if (widget.progress != null)
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: LinearProgressIndicator(
                            value: widget.progress!.clamp(0, 1),
                            minHeight: 3,
                            backgroundColor: Colors.black26,
                          ),
                        ),
                      if (widget.onRemove != null)
                        Positioned(
                          top: 4,
                          right: 4,
                          child: AnimatedOpacity(
                            opacity: _hover ? 1 : 0,
                            duration: const Duration(milliseconds: 150),
                            child: _CardRemoveBtn(widget.onRemove!),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            SizedBox(height: wide ? 8 : 6),
            SizedBox(
              height: (wide ? 14.0 : 12.5) * 1.3 * (wide ? 2 : 1),
              child: Text(
                show.displayTitle,
                maxLines: wide ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: wide ? 14 : 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                  color: scheme.onSurface,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                widget.progressLabel ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SpotlightBanner extends StatefulWidget {
  final List<Show> shows;
  final String eyebrow;
  final void Function(Show)? onOpen;
  final bool landscapePoster;

  const SpotlightBanner(
    this.shows, {
    super.key,
    this.eyebrow = 'SPOTLIGHT',
    this.onOpen,
    this.landscapePoster = false,
  });

  @override
  State<SpotlightBanner> createState() => _SpotlightBannerState();
}

class _SpotlightBannerState extends State<SpotlightBanner>
    with SingleTickerProviderStateMixin {
  final _controller = PageController();
  late final AnimationController _progress = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 8),
  );
  int _index = 0;
  Timer? _timer;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _schedule();
  }

  @override
  void didUpdateWidget(covariant SpotlightBanner old) {
    super.didUpdateWidget(old);
    if (old.shows.length != widget.shows.length) {
      _index = 0;
      if (_controller.hasClients) _controller.jumpToPage(0);
      _schedule();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _progress.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _schedule() {
    _timer?.cancel();
    _progress
      ..stop()
      ..reset();
    if (widget.shows.length < 2) return;
    _progress.forward();
    _timer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (!mounted || _hovered) return;
      _go(_index + 1);
    });
  }

  void _go(int index) {
    final next = index % widget.shows.length;
    _schedule();
    setState(() => _index = next);
    if (_controller.hasClients) {
      _controller.animateToPage(
        next,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _open(Show show) {
    if (widget.onOpen != null) {
      widget.onOpen!(show);
      return;
    }
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => AnimeDetailScreen(show: show)));
  }

  Widget _arrow(IconData icon, VoidCallback onPressed) => Container(
    width: 38,
    height: 38,
    decoration: const BoxDecoration(
      color: Colors.black38,
      shape: BoxShape.circle,
    ),
    child: IconButton(
      icon: Icon(icon, size: 18),
      color: Colors.white,
      tooltip: icon == Icons.chevron_left ? 'Previous slide' : 'Next slide',
      onPressed: onPressed,
    ),
  );

  Widget _slide(Show show) {
    final scheme = Theme.of(context).colorScheme;
    final narrow = MediaQuery.sizeOf(context).width < 700;
    final meta = [
      show.type ?? 'Anime',
      show.status,
      if (show.episodeCount != null) '${show.episodeCount} Episodes',
    ].whereType<String>().toList();
    final banner = show.bannerImage?.isNotEmpty == true
        ? show.bannerImage
        : show.thumbnail;
    final description = (show.description ?? '')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .trim();

    return Stack(
      fit: StackFit.expand,
      children: [
        DangoImage(banner, fit: BoxFit.cover, cacheWidth: 1600),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                scheme.surface.withValues(alpha: 0.98),
                scheme.surface.withValues(alpha: 0.82),
                scheme.surface.withValues(alpha: 0.2),
              ],
              stops: const [0.0, 0.42, 1.0],
            ),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                scheme.surface.withValues(alpha: 0.55),
                Colors.transparent,
                Colors.transparent,
                scheme.surface,
              ],
              stops: const [0.0, 0.25, 0.6, 1.0],
            ),
          ),
        ),
        Align(
          alignment: Alignment.bottomLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1600),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                narrow ? 20 : 32,
                narrow ? 96 : 88,
                narrow ? 20 : 32,
                narrow ? 72 : 80,
              ),
              child: narrow
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.eyebrow.toUpperCase(),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.2,
                            color: scheme.primary,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          show.displayTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 34,
                            height: 1.1,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            shadows: [
                              Shadow(blurRadius: 24, color: Colors.black87),
                            ],
                          ),
                        ),
                        if (meta.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            meta.join('  •  '),
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                        if (show.genres.isNotEmpty || show.score != null) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ...show.genres
                                  .take(3)
                                  .map(
                                    (g) => Text(
                                      g,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.white70,
                                      ),
                                    ),
                                  ),
                              if (show.score != null)
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(
                                      Icons.star,
                                      size: 16,
                                      color: Colors.amber,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      '${show.score}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: Colors.amber,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ],
                        if (description.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          Text(
                            description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.5,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: () => _open(show),
                          icon: const Icon(Icons.play_arrow, size: 18),
                          label: const Text('Watch Now'),
                        ),
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        SizedBox(
                          width: widget.landscapePoster ? 420 : 240,
                          child: AspectRatio(
                            aspectRatio: widget.landscapePoster
                                ? 16 / 9
                                : 2 / 3,
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: DangoImage(
                                show.thumbnail,
                                cacheWidth: 640,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 56),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.eyebrow.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.2,
                                  color: scheme.primary,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                show.displayTitle,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 44,
                                  height: 1.1,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white,
                                  shadows: [
                                    Shadow(
                                      blurRadius: 24,
                                      color: Colors.black87,
                                    ),
                                  ],
                                ),
                              ),
                              if (meta.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Text(
                                  meta.join('  •  '),
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                              if (show.genres.isNotEmpty ||
                                  show.score != null) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ...show.genres
                                        .take(3)
                                        .map(
                                          (g) => Text(
                                            g,
                                            style: const TextStyle(
                                              fontSize: 12,
                                              color: Colors.white70,
                                            ),
                                          ),
                                        ),
                                    if (show.score != null)
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(
                                            Icons.star,
                                            size: 16,
                                            color: Colors.amber,
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            '${show.score}',
                                            style: const TextStyle(
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              color: Colors.amber,
                                            ),
                                          ),
                                        ],
                                      ),
                                  ],
                                ),
                              ],
                              if (description.isNotEmpty) ...[
                                const SizedBox(height: 14),
                                Text(
                                  description,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    height: 1.6,
                                    color: Colors.white70,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 22),
                              FilledButton.icon(
                                onPressed: () => _open(show),
                                icon: const Icon(Icons.play_arrow, size: 18),
                                label: const Text('Watch Now'),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shows = widget.shows;
    final narrow = MediaQuery.sizeOf(context).width < 700;
    final index = _index.clamp(0, shows.length - 1);
    return MouseRegion(
      onEnter: (_) {
        _hovered = true;
        _progress.stop();
      },
      onExit: (_) {
        _hovered = false;
        if (_timer != null) _progress.forward();
      },
      child: SizedBox(
        height: narrow ? 520 : 560,
        child: Stack(
          fit: StackFit.expand,
          children: [
            PageView.builder(
              controller: _controller,
              itemCount: shows.length,
              onPageChanged: (i) => setState(() => _index = i),
              itemBuilder: (_, i) => _slide(shows[i]),
            ),
            Positioned(
              left: narrow ? 20 : 32,
              right: narrow ? 20 : 32,
              bottom: 20,
              child: Row(
                children: [
                  Text(
                    '${(index + 1).toString().padLeft(2, '0')} / ${shows.length.toString().padLeft(2, '0')}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Colors.white70,
                    ),
                  ),
                  const SizedBox(width: 20),
                  Expanded(
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (var i = 0; i < shows.length; i++)
                            GestureDetector(
                              onTap: () => _go(i),
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 200),
                                margin: const EdgeInsets.only(right: 6),
                                width: i == index ? 28 : 10,
                                height: 4,
                                clipBehavior: Clip.antiAlias,
                                decoration: BoxDecoration(
                                  color: Colors.white38,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: i == index
                                    ? AnimatedBuilder(
                                        animation: _progress,
                                        builder: (_, _) => FractionallySizedBox(
                                          alignment: Alignment.centerLeft,
                                          widthFactor: _progress.value,
                                          child: Container(
                                            color: scheme.primary,
                                          ),
                                        ),
                                      )
                                    : null,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 20),
                  _arrow(Icons.chevron_left, () => _go(index - 1)),
                  const SizedBox(width: 8),
                  _arrow(Icons.chevron_right, () => _go(index + 1)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SectionDropdown extends StatelessWidget {
  final String value;
  final Map<String, String> options;
  final ValueChanged<String> onChanged;

  const SectionDropdown({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => DropdownButton<String>(
    value: value,
    isDense: true,
    underline: const SizedBox(),
    dropdownColor: Theme.of(context).colorScheme.surfaceContainerHigh,
    items: [
      for (final e in options.entries)
        DropdownMenuItem(value: e.key, child: Text(e.value)),
    ],
    onChanged: (v) {
      if (v != null) onChanged(v);
    },
  );
}

class WheelDragScroll extends StatefulWidget {
  final ScrollController controller;
  final Widget child;

  const WheelDragScroll({
    super.key,
    required this.controller,
    required this.child,
  });

  @override
  State<WheelDragScroll> createState() => _WheelDragScrollState();
}

class _WheelDragScrollState extends State<WheelDragScroll> {
  double? _dragStartX;
  double? _dragStartOffset;

  void _jumpByDrag(PointerMoveEvent e) {
    if (_dragStartX == null || !widget.controller.hasClients) return;
    final c = widget.controller;
    final target = (_dragStartOffset! - (e.position.dx - _dragStartX!)).clamp(
      0.0,
      c.position.maxScrollExtent,
    );
    c.jumpTo(target);
  }

  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: SystemMouseCursors.grab,
    child: Listener(
      onPointerDown: (e) {
        if (e.kind == PointerDeviceKind.mouse) {
          _dragStartX = e.position.dx;
          _dragStartOffset = widget.controller.hasClients
              ? widget.controller.offset
              : 0.0;
        }
      },
      onPointerMove: (e) {
        if (e.kind == PointerDeviceKind.mouse) _jumpByDrag(e);
      },
      onPointerUp: (_) => _dragStartX = null,
      onPointerCancel: (_) => _dragStartX = null,
      child: widget.child,
    ),
  );
}

class CarouselSection extends StatefulWidget {
  final String title;
  final String? eyebrow;
  final List<Show> shows;
  final bool loading;
  final String? error;
  final String emptyMessage;
  final String? Function(Show show)? badge;
  final String? Function(Show show)? progressLabel;
  final double? Function(Show show)? progress;
  final void Function(Show show)? onTap;
  final void Function(Show show)? onRemove;
  final VoidCallback? onTitleTap;
  final Widget? controls;

  const CarouselSection(
    this.title,
    this.shows, {
    super.key,
    this.eyebrow,
    this.loading = false,
    this.error,
    this.emptyMessage = 'Nothing here yet.',
    this.badge,
    this.progressLabel,
    this.progress,
    this.onTap,
    this.onRemove,
    this.onTitleTap,
    this.controls,
  });

  @override
  State<CarouselSection> createState() => _CarouselSectionState();
}

class _ShowCardSkeleton extends StatelessWidget {
  final double width;
  final bool wide;
  const _ShowCardSkeleton({required this.width, required this.wide});

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme.surfaceContainerHighest;
    return SizedBox(
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: c,
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          SizedBox(height: wide ? 8 : 6),
          Container(
            height: wide ? 14 : 12,
            width: width * 0.85,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          const SizedBox(height: 6),
          Container(
            height: 10,
            width: width * 0.55,
            decoration: BoxDecoration(
              color: c,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      ),
    );
  }
}

class _CarouselSectionState extends State<CarouselSection> {
  final _controller = ScrollController();
  bool _titleHover = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _scroll(double delta) {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final cardWidth = wide ? 150.0 : 120.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: LayoutBuilder(
            builder: (context, c) {
              final narrow = c.maxWidth < 520;
              final title = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.eyebrow != null)
                    Text(
                      widget.eyebrow!,
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  MouseRegion(
                    cursor: widget.onTitleTap == null
                        ? SystemMouseCursors.basic
                        : SystemMouseCursors.click,
                    onEnter: (_) => setState(() => _titleHover = true),
                    onExit: (_) => setState(() => _titleHover = false),
                    child: GestureDetector(
                      onTap: widget.onTitleTap,
                      child: Text(
                        widget.title,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          color: widget.onTitleTap != null && _titleHover
                              ? Theme.of(context).colorScheme.primary
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
              );
              final arrows = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Scroll left',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_left),
                    onPressed: () => _scroll(-(cardWidth * 3)),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: 'Scroll right',
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.chevron_right),
                    onPressed: () => _scroll(cardWidth * 3),
                  ),
                ],
              );
              final controls = widget.controls == null
                  ? const SizedBox.shrink()
                  : SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: widget.controls!,
                    );
              if (narrow) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(child: title),
                        arrows,
                      ],
                    ),
                    if (widget.controls != null) ...[
                      const SizedBox(height: 8),
                      Align(alignment: Alignment.centerLeft, child: controls),
                    ],
                  ],
                );
              }
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(child: title),
                  if (widget.controls != null) ...[
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: controls,
                      ),
                    ),
                    const SizedBox(width: 8),
                  ],
                  arrows,
                ],
              );
            },
          ),
        ),
        SizedBox(
          height: cardWidth * 1.35 + (wide ? 68 : 46),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeOut,
            child: widget.error != null
                ? Center(
                    key: ValueKey('err-${widget.title}'),
                    child: Text(widget.error!),
                  )
                : widget.loading && widget.shows.isEmpty
                ? ListView.separated(
                    key: ValueKey('skel-${widget.title}'),
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: 8,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, _) =>
                        _ShowCardSkeleton(width: cardWidth, wide: wide),
                  )
                : widget.shows.isEmpty
                ? Center(
                    key: ValueKey('empty-${widget.title}'),
                    child: Text(widget.emptyMessage),
                  )
                : WheelDragScroll(
                    key: ValueKey('list-${widget.title}'),
                    controller: _controller,
                    child: ListView.separated(
                      controller: _controller,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      itemCount: widget.shows.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, i) => SizedBox(
                        width: cardWidth,
                        child: RepaintBoundary(
                          child: ShowCard(
                            widget.shows[i],
                            badge: widget.badge?.call(widget.shows[i]),
                            progressLabel: widget.progressLabel?.call(
                              widget.shows[i],
                            ),
                            progress: widget.progress?.call(widget.shows[i]),
                            animationIndex: i,
                            onTap: widget.onTap == null
                                ? null
                                : () => widget.onTap!(widget.shows[i]),
                            onRemove: widget.onRemove == null
                                ? null
                                : () => widget.onRemove!(widget.shows[i]),
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class AsmrWorkCard extends StatefulWidget {
  final AsmrWork work;
  final String? badge;
  final String? progressLabel;
  final double? progress;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final bool listMode;

  const AsmrWorkCard(
    this.work, {
    super.key,
    this.badge,
    this.progressLabel,
    this.progress,
    this.onTap,
    this.onRemove,
    this.listMode = false,
  });

  @override
  State<AsmrWorkCard> createState() => _AsmrWorkCardState();
}

class _AsmrWorkCardState extends State<AsmrWorkCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final work = widget.work;
    final thumb = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: Stack(
          fit: StackFit.expand,
          children: [
            DangoImage(
              work.thumbnail,
              cacheWidth: 420,
              placeholderIcon: Icons.headphones_outlined,
            ),
            if (widget.badge != null)
              Positioned(
                left: 6,
                bottom: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    widget.badge!,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: scheme.onPrimary,
                    ),
                  ),
                ),
              ),
            if (widget.progress != null)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: LinearProgressIndicator(
                  value: widget.progress!.clamp(0, 1),
                  minHeight: 3,
                  backgroundColor: Colors.black26,
                ),
              ),
            if (widget.onRemove != null)
              Positioned(
                top: 4,
                right: 4,
                child: AnimatedOpacity(
                  opacity: _hover ? 1 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: _CardRemoveBtn(widget.onRemove!),
                ),
              ),
          ],
        ),
      ),
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          work.name,
          maxLines: widget.listMode ? 2 : 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: scheme.onSurface,
          ),
        ),
        if (widget.progressLabel != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              widget.progressLabel!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap:
            widget.onTap ??
            () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => AsmrDetailScreen(work: work)),
            ),
        child: widget.listMode
            ? Row(
                children: [
                  SizedBox(width: 180, child: thumb),
                  const SizedBox(width: 12),
                  Expanded(child: info),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [thumb, const SizedBox(height: 6), info],
              ),
      ),
    );
  }
}

class ShowGrid extends StatelessWidget {
  final List<Show> shows;
  final String? Function(Show show)? badge;

  const ShowGrid(this.shows, {super.key, this.badge});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = (constraints.maxWidth / 150).floor().clamp(2, 8);
        return GridView.builder(
          padding: const EdgeInsets.all(16),
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            childAspectRatio: 0.62,
            crossAxisSpacing: 10,
            mainAxisSpacing: 12,
          ),
          itemCount: shows.length,
          itemBuilder: (_, i) =>
              ShowCard(shows[i], badge: badge?.call(shows[i])),
        );
      },
    );
  }
}

class ErrorRetry extends StatelessWidget {
  final String message;
  final Future<void> Function() onRetry;

  const ErrorRetry(this.message, {super.key, required this.onRetry});

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        FilledButton.tonal(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}
