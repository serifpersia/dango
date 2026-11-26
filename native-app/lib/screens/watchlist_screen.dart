import 'package:flutter/material.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../widgets/common.dart';

class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key});

  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen> {
  String status = '';
  List<WatchlistItem>? items;
  String? error;

  static const statuses = [
    '',
    'Watching',
    'Completed',
    'On-Hold',
    'Dropped',
    'Planned',
  ];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => error = null);
    try {
      final list = await DangoApi.I.watchlist(status: status.isEmpty ? null : status);
      if (!mounted) return;
      setState(() => items = list);
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      setState(() => error = e.message);
    } catch (e) {
      setState(() => error = '$e');
    }
  }

  Future<void> _setStatus(WatchlistItem item, String newStatus) async {
    await DangoApi.I.watchlistSetStatus(item.show.id, newStatus);
    _load();
  }

  Future<void> _remove(WatchlistItem item) async {
    await DangoApi.I.watchlistRemove(item.show.id);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            children: [
              for (final s in statuses)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(s.isEmpty ? 'All' : s),
                    selected: status == s,
                    onSelected: (_) {
                      setState(() => status = s);
                      _load();
                    },
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: error != null
              ? ErrorRetry(error!, onRetry: _load)
              : items == null
                  ? const Center(child: CircularProgressIndicator())
                  : items!.isEmpty
                      ? const Center(child: Text('Nothing here yet'))
                      : LayoutBuilder(builder: (context, constraints) {
                          final columns =
                              (constraints.maxWidth / 160).floor().clamp(2, 8);
                          return GridView.builder(
                            padding: const EdgeInsets.all(16),
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: columns,
                              childAspectRatio: 0.62,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 12,
                            ),
                            itemCount: items!.length,
                            itemBuilder: (_, i) {
                              final item = items![i];
                              return Stack(
                                children: [
                                  Positioned.fill(
                                    child: ShowCard(item.show,
                                        badge: item.status),
                                  ),
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: PopupMenuButton<String>(
                                      icon: const Icon(Icons.more_vert,
                                          size: 20, shadows: [
                                        Shadow(blurRadius: 8)
                                      ]),
                                      onSelected: (v) {
                                        if (v == '__remove') {
                                          _remove(item);
                                        } else {
                                          _setStatus(item, v);
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        const PopupMenuItem(
                                            value: 'Watching',
                                            child: Text('Watching')),
                                        const PopupMenuItem(
                                            value: 'Completed',
                                            child: Text('Completed')),
                                        const PopupMenuItem(
                                            value: 'On-Hold',
                                            child: Text('On-Hold')),
                                        const PopupMenuItem(
                                            value: 'Dropped',
                                            child: Text('Dropped')),
                                        const PopupMenuItem(
                                            value: 'Planned',
                                            child: Text('Planned')),
                                        const PopupMenuDivider(),
                                        const PopupMenuItem(
                                            value: '__remove',
                                            child: Text('Remove',
                                                style: TextStyle(
                                                    color: Colors.red))),
                                      ],
                                    ),
                                  ),
                                ],
                              );
                            },
                          );
                        }),
        ),
      ],
    );
  }
}
