import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/refresh_bus.dart';
import '../widgets/common.dart';
import 'manga_read_screen.dart';

class MangaInfoScreen extends StatefulWidget {
  final String provider;
  final String mangaId;
  final MangaSummary? seed;

  const MangaInfoScreen({
    super.key,
    required this.provider,
    required this.mangaId,
    this.seed,
  });

  @override
  State<MangaInfoScreen> createState() => _MangaInfoScreenState();
}

class _MangaInfoScreenState extends State<MangaInfoScreen> {
  MangaDetail? detail;
  Map<dynamic, dynamic> libCheck = const {'inLibrary': false};
  List<MangaProgressRow> progress = const [];
  bool loading = true;
  String? error;
  bool chapterAsc = true;
  String chapterQuery = '';
  final _scroll = ScrollController();
  final _chapterQ = TextEditingController();

  String get libId => mangaLibraryId(widget.provider, widget.mangaId);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _scroll.dispose();
    _chapterQ.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      try {
        await DangoApi.I.providers(kind: 'manga');
      } catch (_) {}
      final consent = await DangoApi.I.getPref('agreedToViewMature') == 'true';
      final results = await Future.wait<dynamic>([
        DangoApi.I.mangaInfo(
          widget.provider,
          widget.mangaId,
          rating: consent ? 'safe,suggestive,erotica,pornographic' : 'safe',
          mature: consent,
        ),
        DangoApi.I.mangaLibraryCheck(libId),
        DangoApi.I.mangaProgressByManga(libId),
      ]);
      if (!mounted) return;
      setState(() {
        detail = results[0] as MangaDetail?;
        libCheck = results[1] as Map<dynamic, dynamic>;
        progress = results[2] as List<MangaProgressRow>;
        loading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (e.isProviderAuth && mounted) {
        final ok = await promptProviderAuth(
          context,
          providerId: e.provider ?? widget.provider,
        );
        if (ok && mounted) {
          _load();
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

  MangaProgressRow? _progressFor(String chapterId) {
    MangaProgressRow? best;
    for (final r in progress) {
      if (r.chapterId != chapterId) continue;
      if (best == null || r.updatedAt > best.updatedAt) best = r;
    }
    return best;
  }

  ({MangaChapter chapter, int page})? get _resumeTarget {
    final d = detail;
    if (d == null) return null;
    final sorted = [...progress]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    for (final row in sorted) {
      for (final c in d.chapters) {
        if (c.id == row.chapterId && !c.isExternal) {
          return (chapter: c, page: row.page > 0 ? row.page - 1 : 0);
        }
      }
    }
    for (final c in d.chapters) {
      if (!c.isExternal) return (chapter: c, page: 0);
    }
    return null;
  }

  bool get _hasProgress => progress.isNotEmpty;

  Future<void> _refreshCheck() async {
    final check = await DangoApi.I.mangaLibraryCheck(libId);
    if (mounted) setState(() => libCheck = check);
  }

  Future<void> _addToLibrary() async {
    final d = detail;
    final s = d ?? widget.seed;
    if (s == null) return;
    try {
      await DangoApi.I.mangaLibraryAdd(
        provider: widget.provider,
        mangaId: widget.mangaId,
        title: s.title,
        cover: s.rawCover,
        author: d?.author,
        altTitle: s.altTitle,
        contentRating: s.contentRating,
      );
      await _refreshCheck();
      bumpLibraryRevision();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('Reading list update failed: $e')));
    }
  }

  Future<void> _setStatus(String status) async {
    try {
      await DangoApi.I.mangaLibrarySetStatus(libId, status);
      await _refreshCheck();
      bumpLibraryRevision();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Status update failed: $e')));
    }
  }

  Future<void> _removeFromLibrary() async {
    try {
      await DangoApi.I.mangaLibraryRemove(libId);
      await _refreshCheck();
      bumpLibraryRevision();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Remove failed: $e')));
    }
  }

  Future<void> _resetProgress() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset reading progress?'),
        content: const Text('All saved pages for this title will be cleared.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DangoApi.I.mangaProgressRemove(libId);
      bumpLibraryRevision();
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Reset failed: $e')));
    }
  }

  Future<void> _openChapter(MangaChapter ch, {int page = 0}) async {
    final d = detail;
    if (d == null) return;
    if (ch.isExternal) {
      final uri = Uri.tryParse(ch.externalUrl!);
      if (uri != null) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MangaReadScreen(
          provider: widget.provider,
          libraryId: libId,
          mangaTitle: d.title,
          cover: d.rawCover,
          altTitle: d.altTitle,
          contentRating: d.contentRating,
          chapters: d.chapters,
          chapter: ch,
          initialPage: page,
        ),
      ),
    );
    bumpLibraryRevision();
    if (mounted) _load();
  }

  Widget _chaptersSection(MangaDetail d) {
    final scheme = Theme.of(context).colorScheme;
    final q = chapterQuery.trim().toLowerCase();
    var list = d.chapters
        .where(
          (c) =>
              q.isEmpty ||
              '${c.number} ${c.title ?? ''} ${c.group ?? ''}'
                  .toLowerCase()
                  .contains(q),
        )
        .toList();
    if (!chapterAsc) list = list.reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionHeader(
          'Chapters',
          trailing: Text(
            '${d.chapters.length}',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _chapterQ,
                decoration: const InputDecoration(
                  hintText: 'Search chapters...',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => chapterQuery = v),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: chapterAsc ? 'Newest first' : 'Oldest first',
              icon: Icon(
                chapterAsc ? Icons.arrow_downward : Icons.arrow_upward,
              ),
              onPressed: () => setState(() => chapterAsc = !chapterAsc),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (list.isEmpty)
          const EmptyState(
            icon: Icons.menu_book_outlined,
            message: 'No chapters found',
          )
        else
          for (final ch in list)
            () {
              final row = _progressFor(ch.id);
              final done =
                  row != null && row.pageCount > 0 && row.page >= row.pageCount;
              final inProgress = row != null && row.page > 0 && !done;
              final sub = [
                if (ch.volume?.isNotEmpty == true) 'Vol. ${ch.volume}',
                if (ch.group?.isNotEmpty == true) ch.group!,
                if (ch.pages != null) '${ch.pages} pages',
                if (ch.publishedAt != null && ch.publishedAt!.length >= 10)
                  ch.publishedAt!.substring(0, 10),
              ].join(' · ');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: scheme.surfaceContainerLow,
                  clipBehavior: Clip.antiAlias,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: scheme.outlineVariant.withValues(alpha: 0.25),
                    ),
                  ),
                  child: ListTile(
                    leading: Icon(
                      ch.isExternal
                          ? Icons.open_in_new
                          : done
                          ? Icons.check_circle
                          : inProgress
                          ? Icons.play_circle
                          : Icons.menu_book_outlined,
                      color: done || inProgress ? scheme.primary : null,
                    ),
                    title: Text(ch.label),
                    subtitle: sub.isEmpty ? null : Text(sub),
                    trailing: row != null && inProgress
                        ? Text(
                            'p. ${row.page}/${row.pageCount > 0 ? row.pageCount : '?'}',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          )
                        : null,
                    onTap: () => _openChapter(
                      ch,
                      page: row != null && row.page > 0 ? row.page - 1 : 0,
                    ),
                  ),
                ),
              );
            }(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = detail;
    final seed = widget.seed;
    final inLib = libCheck['inLibrary'] == true;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: CustomScrollView(
        controller: _scroll,
        slivers: [
          DetailAppBar(
            bannerUrl: d?.cover.isNotEmpty == true
                ? d!.cover
                : (seed?.cover.isNotEmpty == true ? seed!.cover : null),
            expandedHeight: 200,
          ),
          if (loading)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: CircularProgressIndicator()),
            )
          else if (error != null)
            SliverFillRemaining(
              hasScrollBody: false,
              child: ErrorRetry(error!, onRetry: _load),
            )
          else if (d == null)
            const SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(
                icon: Icons.menu_book_outlined,
                message: 'Manga not found',
              ),
            )
          else
            SliverPadding(
              padding: contentPadding(context),
              sliver: SliverToBoxAdapter(
                child: LayoutBuilder(
                  builder: (context, c) {
                    final wide = c.maxWidth >= Breakpoints.desktop;
                    final resume = _resumeTarget;
                    final meta = [
                      if (d.author?.isNotEmpty == true) d.author!,
                      if (d.artist?.isNotEmpty == true && d.artist != d.author)
                        d.artist!,
                      if (d.year != null) '${d.year}',
                      if (d.status?.isNotEmpty == true) d.status!,
                      if (d.type?.isNotEmpty == true) d.type!,
                    ].join(' · ');
                    final hero = DetailHero(
                      posterUrl: d.cover.isNotEmpty ? d.cover : null,
                      heroTag: 'manga-$libId',
                      posterIcon: Icons.menu_book_outlined,
                      posterWidth: wide ? 200 : 140,
                      posterAspect: 3 / 4,
                      title: d.title,
                      meta: meta.isEmpty ? null : meta,
                      genres: d.genres,
                      actions: [
                        FilledButton.icon(
                          onPressed: resume == null
                              ? null
                              : () => _openChapter(
                                  resume.chapter,
                                  page: resume.page,
                                ),
                          icon: const Icon(Icons.menu_book),
                          label: Text(
                            _hasProgress
                                ? 'Continue Ch. ${resume?.chapter.number ?? ''}'
                                : 'Start Reading',
                          ),
                        ),
                        WatchlistStatusButton(
                          status: inLib
                              ? (libCheck['status']?.toString() ?? 'Reading')
                              : null,
                          statuses: mangaStatuses,
                          addLabel: 'Add to Reading List',
                          onAdd: _addToLibrary,
                          onStatus: _setStatus,
                          onRemove: _removeFromLibrary,
                        ),
                        if (_hasProgress)
                          TextButton.icon(
                            onPressed: _resetProgress,
                            icon: const Icon(Icons.restart_alt, size: 18),
                            label: const Text('Reset progress'),
                          ),
                      ],
                    );
                    final description = d.description?.isNotEmpty == true
                        ? ExpandableText(
                            d.description!,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.5,
                            ),
                          )
                        : null;
                    final chapters = _chaptersSection(d);
                    if (!wide) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 32),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            hero,
                            if (description != null) ...[
                              const SizedBox(height: 20),
                              description,
                            ],
                            const SizedBox(height: 24),
                            chapters,
                          ],
                        ),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 32),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 5,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                hero,
                                if (description != null) ...[
                                  const SizedBox(height: 20),
                                  description,
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 32),
                          Expanded(flex: 4, child: chapters),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}
