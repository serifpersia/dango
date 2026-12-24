import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shimmer/shimmer.dart';

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/format.dart';
import '../core/models.dart';
import '../screens/anime_detail_screen.dart';
import '../screens/asmr_detail_screen.dart';
import '../screens/manga_info_screen.dart';
import '../screens/provider_web_auth_screen.dart';
import '../screens/tv_detail_screen.dart';

EdgeInsets contentPadding(
  BuildContext context, {
  double maxWidth = 1100,
  double min = 16,
  double vertical = 16,
}) {
  final width = MediaQuery.sizeOf(context).width;
  final horizontal = ((width - maxWidth) / 2).clamp(min, double.infinity);
  return EdgeInsets.symmetric(horizontal: horizontal, vertical: vertical);
}

Future<bool> promptProviderAuth(
  BuildContext context, {
  required String providerId,
  ProviderInfo? info,
}) async {
  info ??= await DangoApi.I.findProviderInfo(providerId);
  final auth = info?.auth ?? const ProviderAuth();
  final label = info?.label ?? providerId;
  final cookieName = auth.cookieName.isNotEmpty
      ? auth.cookieName
      : 'cf_clearance';
  final needsUa = info == null ? true : auth.needsUa;
  final existing = await DangoApi.I.getProviderAuth(providerId);
  final cookieCtl = TextEditingController(text: existing.cookie);
  final uaCtl = TextEditingController(text: existing.ua);
  final siteUrlCtl = TextEditingController(text: auth.siteUrl);
  if (!context.mounted) return false;
  String? formError;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text('$label authentication'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (auth.instructions.isNotEmpty) Text(auth.instructions),
              if (auth.siteUrl.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: SelectableText(
                    'Site: ${auth.siteUrl}',
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              if (Platform.isAndroid) ...[
                if (auth.siteUrl.isEmpty) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: siteUrlCtl,
                    keyboardType: TextInputType.url,
                    onChanged: (_) {
                      if (formError != null) setLocal(() => formError = null);
                    },
                    decoration: const InputDecoration(
                      labelText: 'Site URL (for WebView)',
                      hintText: 'https://example.com',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.tonalIcon(
                    icon: const Icon(Icons.public),
                    label: Text(
                      existing.cookie.isNotEmpty
                          ? 'Re-verify in WebView'
                          : 'Verify in WebView',
                    ),
                    onPressed: () async {
                      final targetUrl = siteUrlCtl.text.trim();
                      final uri = Uri.tryParse(targetUrl);
                      if (uri == null ||
                          (uri.scheme != 'http' && uri.scheme != 'https') ||
                          uri.host.isEmpty) {
                        setLocal(
                          () => formError = 'Enter a valid http(s) Site URL to open in WebView.',
                        );
                        return;
                      }
                      final res = await Navigator.of(ctx)
                          .push<ProviderWebAuthResult>(
                            MaterialPageRoute(
                              builder: (_) => ProviderWebAuthScreen(
                                title: '$label verification',
                                siteUrl: targetUrl,
                                cookieName: cookieName,
                                previousCookie: existing.cookie,
                              ),
                            ),
                          );
                      if (res == null || !ctx.mounted) return;
                      cookieCtl.text = res.cookie;
                      if (res.ua.isNotEmpty) {
                        uaCtl.text = res.ua;
                      }
                      if (!needsUa || uaCtl.text.trim().isNotEmpty) {
                        Navigator.pop(ctx, true);
                      } else {
                        setLocal(() => formError = null);
                      }
                    },
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: cookieCtl,
                maxLines: 3,
                onChanged: (_) {
                  if (formError != null) setLocal(() => formError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Cookie ($cookieName)',
                  hintText: 'Paste cookie value',
                ),
              ),
              if (needsUa) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: uaCtl,
                  decoration: const InputDecoration(
                    labelText: 'User-Agent',
                    hintText: 'Paste browser UA',
                  ),
                ),
              ],
              if (formError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    formError!,
                    style: TextStyle(
                      color: Theme.of(ctx).colorScheme.error,
                      fontSize: 12,
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              cookieCtl.clear();
              uaCtl.clear();
              setLocal(() => formError = null);
            },
            child: const Text('Clear'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final cookie = cookieCtl.text.trim();
              if (cookie.isEmpty) {
                setLocal(() => formError = 'Cookie is required.');
                return;
              }
              if (cookie.startsWith('Mozilla/')) {
                setLocal(
                  () => formError =
                      'That looks like a User-Agent, not a cookie - '
                      'paste only the cookie value.',
                );
                return;
              }
              if (needsUa && uaCtl.text.trim().isEmpty) {
                setLocal(() => formError = 'User-Agent is required.');
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (ok != true) return false;
  await DangoApi.I.setProviderAuth(
    providerId,
    cookie: cookieCtl.text.trim(),
    ua: uaCtl.text.trim(),
  );
  return true;
}

class DetailAppBar extends StatelessWidget {
  final String? bannerUrl;
  final double expandedHeight;

  const DetailAppBar({super.key, this.bannerUrl, this.expandedHeight = 220});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SliverAppBar(
      expandedHeight: expandedHeight,
      pinned: true,
      automaticallyImplyLeading: false,
      leading: IconButton.filled(
        style: IconButton.styleFrom(
          backgroundColor: Colors.black54,
          foregroundColor: Colors.white,
          hoverColor: Colors.black87,
        ),
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(Icons.arrow_back),
      ),
      flexibleSpace: FlexibleSpaceBar(
        background: Stack(
          fit: StackFit.expand,
          children: [
            if (bannerUrl != null && bannerUrl!.isNotEmpty)
              DangoImage(bannerUrl)
            else
              ColoredBox(color: scheme.surfaceContainerHighest),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black54],
                  stops: [0.55, 1],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class DetailHero extends StatelessWidget {
  final String? posterUrl;
  final String? heroTag;
  final IconData posterIcon;
  final double posterWidth;
  final double posterAspect;
  final String title;
  final String? meta;
  final String? scoreText;
  final List<String> genres;
  final List<Widget> actions;
  final Widget? extra;

  const DetailHero({
    super.key,
    this.posterUrl,
    this.heroTag,
    this.posterIcon = Icons.movie_outlined,
    this.posterWidth = 120,
    this.posterAspect = 2 / 3,
    required this.title,
    this.meta,
    this.scoreText,
    this.genres = const [],
    this.actions = const [],
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    Widget poster = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.4)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black26,
            blurRadius: 14,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(16),
        child: SizedBox(
          width: posterWidth,
          child: AspectRatio(
            aspectRatio: posterAspect,
            child: DangoImage(
              posterUrl,
              cacheWidth: (posterWidth * 2).round(),
              placeholderIcon: posterIcon,
            ),
          ),
        ),
      ),
    );
    if (heroTag != null) {
      poster = Hero(tag: heroTag!, child: poster);
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        poster,
        const SizedBox(width: 20),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  height: 1.15,
                ),
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              if (meta != null && meta!.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  meta!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (scoreText != null) ...[
                const SizedBox(height: 8),
                _ScoreChip(scoreText!),
              ],
              if (genres.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final g in genres) _GenreChip(g)],
                ),
              ],
              if (extra != null) ...[const SizedBox(height: 12), extra!],
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: actions,
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _ScoreChip extends StatelessWidget {
  final String text;
  const _ScoreChip(this.text);

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: Colors.amber.withValues(alpha: 0.15),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Icons.star_rounded, size: 16, color: Colors.amber),
        const SizedBox(width: 3),
        Text(
          text,
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12.5),
        ),
      ],
    ),
  );
}

class _GenreChip extends StatelessWidget {
  final String label;
  const _GenreChip(this.label);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;

  const SectionHeader(this.title, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    ),
  );
}

class SectionTitle extends StatefulWidget {
  final String title;
  final String? eyebrow;
  final VoidCallback? onTap;

  const SectionTitle(this.title, {super.key, this.eyebrow, this.onTap});

  @override
  State<SectionTitle> createState() => _SectionTitleState();
}

class _SectionTitleState extends State<SectionTitle> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.eyebrow != null)
          Text(
            widget.eyebrow!,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: scheme.onSurfaceVariant),
          ),
        MouseRegion(
          cursor: widget.onTap == null
              ? SystemMouseCursors.basic
              : SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            onTap: widget.onTap,
            child: Text(
              widget.title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                color: widget.onTap != null && _hover ? scheme.primary : null,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class DangoPanel extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;

  const DangoPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.radius = 14,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.25),
        ),
      ),
      child: child,
    );
  }
}

class FilterDropdown<T> extends StatelessWidget {
  final String? label;
  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final double? width;

  const FilterDropdown({
    super.key,
    this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.width,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: options.containsKey(value) ? value : options.keys.first,
          isDense: true,
          isExpanded: true,
          items: [
            for (final e in options.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        ),
      ),
    ),
  );
}

class LoadMoreIndicator extends StatelessWidget {
  final bool visible;

  const LoadMoreIndicator({super.key, this.visible = true});

  @override
  Widget build(BuildContext context) => visible
      ? const LinearProgressIndicator(minHeight: 2)
      : const SizedBox.shrink();
}

class WatchlistStatusButton extends StatelessWidget {
  final String? status;
  final List<String> statuses;
  final String addLabel;
  final VoidCallback onAdd;
  final ValueChanged<String> onStatus;
  final VoidCallback onRemove;

  const WatchlistStatusButton({
    super.key,
    required this.status,
    required this.statuses,
    required this.addLabel,
    required this.onAdd,
    required this.onStatus,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = status;
    if (current == null) {
      return OutlinedButton.icon(
        onPressed: onAdd,
        icon: const Icon(Icons.add),
        label: Text(addLabel),
      );
    }
    return MenuAnchor(
      menuChildren: [
        for (final s in statuses)
          MenuItemButton(
            onPressed: () => onStatus(s),
            leadingIcon: Icon(
              s == current ? Icons.check : Icons.circle_outlined,
              size: 16,
            ),
            child: Text(s),
          ),
        const Divider(),
        MenuItemButton(
          onPressed: onRemove,
          leadingIcon: Icon(
            Icons.delete_outline,
            size: 16,
            color: scheme.error,
          ),
          child: Text(
            'Remove from Watchlist',
            style: TextStyle(color: scheme.error),
          ),
        ),
      ],
      builder: (context, controller, _) => OutlinedButton.icon(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.check),
        label: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(current),
            const Icon(Icons.arrow_drop_down, size: 18),
          ],
        ),
      ),
    );
  }
}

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

class MatureBadge extends StatelessWidget {
  const MatureBadge({super.key});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: const Color(0xFFD32F2F),
      borderRadius: BorderRadius.circular(6),
    ),
    child: const Text(
      '18+',
      style: TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.bold,
        color: Colors.white,
        height: 1.2,
      ),
    ),
  );
}

class ContentTypeBadge extends StatelessWidget {
  final String type;

  const ContentTypeBadge(this.type, {super.key});

  String get _label {
    switch (type.trim().toUpperCase()) {
      case 'MOVIE':
        return 'Movie';
      case 'TV_SHORT':
        return 'TV Short';
      case 'SPECIAL':
        return 'Special';
      default:
        return type.trim().toUpperCase();
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.black.withValues(alpha: 0.65),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      _label,
      style: const TextStyle(
        fontSize: 10,
        fontWeight: FontWeight.bold,
        color: Colors.white,
        height: 1.2,
      ),
    ),
  );
}

Future<void> openShowDetail(BuildContext context, Show show) {
  if (show.type == 'manga') {
    final parsed = parseMangaKey(show.id);
    if (parsed != null) {
      return Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => MangaInfoScreen(
            provider: parsed.provider,
            mangaId: parsed.id,
            seed: MangaSummary(
              id: parsed.id,
              provider: parsed.provider,
              title: show.name,
              cover: show.thumbnail ?? '',
              rawCover: show.thumbnail ?? '',
              status: show.status,
              year: show.year,
              description: show.description,
              genres: show.genres,
            ),
          ),
        ),
      );
    }
  }
  return Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => (show.type == 'movie' || show.type == 'tv')
          ? TvDetailScreen(show: show)
          : AnimeDetailScreen(show: show),
    ),
  );
}

class ShowCard extends StatefulWidget {
  final Show show;
  final String? badge;
  final String? heroTag;
  final String? progressLabel;
  final double? progress;
  final VoidCallback? onTap;
  final VoidCallback? onRemove;
  final int animationIndex;

  const ShowCard(
    this.show, {
    super.key,
    this.badge,
    this.heroTag,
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
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.wide;
    final show = widget.show;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: widget.onTap ?? () => openShowDetail(context, show),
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
                      if (widget.heroTag != null)
                        Hero(
                          tag: widget.heroTag!,
                          child: DangoImage(
                            show.thumbnail,
                            cacheWidth: wide ? 400 : 300,
                          ),
                        )
                      else
                        DangoImage(
                          show.thumbnail,
                          cacheWidth: wide ? 400 : 300,
                        ),
                      if (show.type != null && show.type!.trim().isNotEmpty)
                        Positioned(
                          top: 6,
                          left: 6,
                          child: ContentTypeBadge(show.type!),
                        ),
                      if (show.isAdult)
                        const Positioned(
                          bottom: 6,
                          right: 6,
                          child: MatureBadge(),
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

  static double heightFor(BuildContext context) =>
      MediaQuery.sizeOf(context).width < Breakpoints.tablet ? 520 : 560;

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
    final narrow = MediaQuery.sizeOf(context).width < Breakpoints.tablet;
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
    final narrow = MediaQuery.sizeOf(context).width < Breakpoints.tablet;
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
        height: SpotlightBanner.heightFor(context),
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

  @override
  void didUpdateWidget(CarouselSection old) {
    super.didUpdateWidget(old);
    final changed =
        old.shows.length != widget.shows.length ||
        (old.shows.isNotEmpty &&
            widget.shows.isNotEmpty &&
            old.shows.first.id != widget.shows.first.id);
    if (!changed) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _controller.hasClients) _controller.jumpTo(0);
    });
  }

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
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.desktop;
    final cardWidth = wide ? 150.0 : 120.0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: LayoutBuilder(
            builder: (context, c) {
              final narrow = c.maxWidth < Breakpoints.compact;
              final title = SectionTitle(
                widget.title,
                eyebrow: widget.eyebrow,
                onTap: widget.onTitleTap,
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
                ? Shimmer.fromColors(
                    key: ValueKey('skel-${widget.title}'),
                    baseColor: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    highlightColor: Color.lerp(
                      Theme.of(context).colorScheme.surfaceContainerHighest,
                      Theme.of(context).colorScheme.onSurface,
                      0.12,
                    )!,
                    child: ListView.separated(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      scrollDirection: Axis.horizontal,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: 8,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (_, _) =>
                          _ShowCardSkeleton(width: cardWidth, wide: wide),
                    ),
                  )
                : widget.shows.isEmpty
                ? Center(
                    key: ValueKey('empty-${widget.title}'),
                    child: Text(widget.emptyMessage),
                  )
                : ListView.separated(
                    key: ValueKey('list-${widget.title}'),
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
            if (work.isAdult)
              const Positioned(bottom: 6, right: 6, child: MatureBadge()),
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
        final columns = constraints.maxWidth < Breakpoints.mobile
            ? 3
            : (constraints.maxWidth / 150).floor().clamp(3, 8);
        final counts = <String, int>{};
        for (final s in shows) {
          counts[s.id] = (counts[s.id] ?? 0) + 1;
        }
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
          itemBuilder: (_, i) => ShowCard(
            shows[i],
            badge: badge?.call(shows[i]),
            heroTag: counts[shows[i].id] == 1 ? 'show-${shows[i].id}' : null,
          ),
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
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.error_outline,
            size: 40,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 12),
          Text(message, textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.tonal(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}

class DetailSkeleton extends StatelessWidget {
  const DetailSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = scheme.surfaceContainerHighest;
    Widget block({double? width, required double height, double radius = 8}) =>
        Container(
          width: width,
          height: height,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(radius),
          ),
        );
    return Shimmer.fromColors(
      baseColor: color,
      highlightColor: Color.lerp(color, scheme.onSurface, 0.12)!,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              block(width: 180, height: 101, radius: 12),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    block(height: 22),
                    const SizedBox(height: 8),
                    block(width: 120, height: 14),
                    const SizedBox(height: 16),
                    block(width: 220, height: 36),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          for (var i = 0; i < 6; i++) ...[
            block(height: 56, radius: 12),
            const SizedBox(height: 8),
          ],
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String message;
  final String? hint;

  const EmptyState({
    super.key,
    required this.icon,
    required this.message,
    this.hint,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: scheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (hint != null) ...[
              const SizedBox(height: 4),
              Text(
                hint!,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class ExpandableText extends StatefulWidget {
  final String text;
  final int maxLines;
  final TextStyle? style;

  const ExpandableText(this.text, {super.key, this.maxLines = 5, this.style});

  @override
  State<ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<ExpandableText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, c) {
        final style = widget.style ?? DefaultTextStyle.of(context).style;
        final tp = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: widget.maxLines,
          textDirection: Directionality.of(context),
        )..layout(maxWidth: c.maxWidth);
        final overflows = tp.didExceedMaxLines;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.text,
              maxLines: _expanded ? null : widget.maxLines,
              overflow: _expanded ? null : TextOverflow.ellipsis,
              style: style,
            ),
            if (overflows)
              TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  foregroundColor: scheme.primary,
                ),
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? 'Show less' : 'Read more'),
              ),
          ],
        );
      },
    );
  }
}

ImageProvider? avatarImageProvider(String? img) {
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

({String? label, double? progress}) continueProgress(
  num currentTime,
  num duration,
) {
  final ct = currentTime.toDouble();
  final dur = duration.toDouble();
  if (ct > 5 && dur > 5 && ct < dur * 0.8) {
    return (
      label: '${formatDuration(ct)} / ${formatDuration(dur)}',
      progress: ct / dur,
    );
  }
  if (ct > 0 && (dur <= 5 || ct >= dur * 0.8)) {
    return (label: 'Watched', progress: 1);
  }
  return (label: null, progress: null);
}

Future<bool?> confirmRemoveProgress(BuildContext context, String title) {
  return showDialog<bool>(
    context: context,
    builder: (ctx) {
      var also = false;
      return StatefulBuilder(
        builder: (ctx, setDialog) => AlertDialog(
          title: const Text('Reset Progress'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Are you sure you want to remove your watch progress for "$title"?',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: also,
                onChanged: (v) => setDialog(() => also = v ?? false),
                title: const Text('Also remove from my watchlist'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('No'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, also),
              child: const Text('Yes'),
            ),
          ],
        ),
      );
    },
  );
}

ButtonSegment<T> iconSegment<T>({
  required T value,
  required IconData icon,
  required String label,
  required bool compact,
}) => ButtonSegment(
  value: value,
  tooltip: label,
  icon: compact ? null : Icon(icon),
  label: compact ? Icon(icon) : Text(label),
);
