import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'asmr_detail_screen.dart';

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
      final items = await DangoApi.I.asmrContinueListening(limit: 24);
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

  @override
  Widget build(BuildContext context) {
    final items = continueItems ?? const [];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Pick up where you left off',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                'Continue Listening',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ],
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
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.headphones_outlined),
                title: const Text('Nothing playing yet'),
                subtitle: const Text('Play an ASMR track to see it here.'),
              ),
            ),
          )
        else
          SizedBox(
            height: 170,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) {
                final item = items[i];
                final total = item.duration <= 0
                    ? 0.0
                    : (item.currentTime / item.duration).toDouble();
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
                    progress: total,
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => AsmrDetailScreen(
                          work: AsmrWork(
                            id: item.rjCode,
                            name: item.title,
                            thumbnail: item.thumbnail,
                            isAdult: item.isAdult,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 20, 16, 0),
          child: Text(
            'Browse ASMR from Search. A simple listening list view is available in Watchlist.',
            style: TextStyle(fontSize: 13),
          ),
        ),
      ],
    );
  }
}
