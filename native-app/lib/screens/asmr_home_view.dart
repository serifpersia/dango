import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'asmr_detail_screen.dart';
import 'asmr_player_screen.dart';
import 'watchlist_screen.dart';

class AsmrHomeView extends StatefulWidget {
  final int refreshTick;
  const AsmrHomeView({super.key, this.refreshTick = 0});
  @override
  State<AsmrHomeView> createState() => _AsmrHomeViewState();
}

class _AsmrHomeViewState extends State<AsmrHomeView> {
  List<AsmrContinueItem>? continueItems;
  String? continueError;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(AsmrHomeView old) {
    super.didUpdateWidget(old);
    if (old.refreshTick != widget.refreshTick) _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      continueError = null;
    });
    try {
      final mature = await DangoApi.I.getPref('agreedToViewMature');
      final items = await DangoApi.I.asmrContinueListening(
        limit: 24,
        allowAdult: mature == 'true',
      );
      if (!mounted) return;
      setState(() {
        continueItems = items;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        continueError = '$e';
        loading = false;
      });
    }
  }

  Future<void> _resume(AsmrContinueItem item) async {
    final work = AsmrWork(
      id: item.rjCode,
      name: item.title,
      thumbnail: item.thumbnail,
      isAdult: item.isAdult,
    );
    try {
      final detail = await DangoApi.I.asmrWork(item.rjCode);
      if (!mounted || detail == null || detail.tracks.isEmpty) {
        if (mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => AsmrDetailScreen(work: work)),
          );
        }
        return;
      }
      final idx = item.trackIndex.clamp(0, detail.tracks.length - 1);
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => AsmrPlayerScreen(
            work: work,
            detail: detail,
            initialTrackIndex: idx,
            initialSeekSeconds: item.currentTime > 0
                ? item.currentTime.toInt()
                : null,
          ),
        ),
      );
      if (mounted) _load();
    } catch (_) {
      if (mounted) {
        Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => AsmrDetailScreen(work: work)));
      }
    }
  }

  Future<void> _removeContinue(AsmrContinueItem item) async {
    final alsoWatchlist = await confirmRemoveProgress(context, item.title);
    if (alsoWatchlist == null) return;
    try {
      await DangoApi.I.asmrProgressRemoveMany([item.rjCode]);
      if (alsoWatchlist) await DangoApi.I.asmrLibraryRemove(item.rjCode);
      if (mounted) _load();
    } catch (e) {
      if (mounted) setState(() => continueError = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = continueItems ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: SectionTitle(
            'Continue Listening',
            eyebrow: 'Pick up where you left off',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => const WatchlistScreen(
                  initialStatus: 'Continue Listening',
                  contentType: AppContentType.asmr,
                ),
              ),
            ),
          ),
        ),
        if (loading)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (continueError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: ErrorRetry(continueError!, onRetry: _load),
          )
        else if (items.isEmpty)
          const EmptyState(
            icon: Icons.headphones_outlined,
            message: 'Nothing playing yet',
            hint: 'Play an ASMR track to see it here.',
          )
        else
          SizedBox(
            height:
                190 +
                (MediaQuery.textScalerOf(context).scale(1.0) - 1).clamp(
                      0.0,
                      1.5,
                    ) *
                    40,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final item = items[i];
                final p = continueProgress(item.currentTime, item.duration);
                return SizedBox(
                  width: 220,
                  child: AsmrWorkCard(
                    AsmrWork(
                      id: item.rjCode,
                      name: item.title,
                      thumbnail: item.thumbnail,
                      isAdult: item.isAdult,
                    ),
                    badge: 'Track ${item.trackIndex + 1}',
                    progressLabel: item.progressLabel,
                    progress: p.progress,
                    onTap: () => _resume(item),
                    onRemove: () => _removeContinue(item),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}
