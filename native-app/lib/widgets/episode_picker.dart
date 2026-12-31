import 'package:material_ui/material_ui.dart';

import 'common.dart';

class EpisodePickerItem {
  final String id;
  final String label;
  final String? sublabel;
  final String? thumbnail;
  final bool watched;

  const EpisodePickerItem({
    required this.id,
    required this.label,
    this.sublabel,
    this.thumbnail,
    this.watched = false,
  });
}

List<EpisodePickerItem> stringEpisodeItems(
  List<String> episodes, {
  Set<String> watched = const {},
}) => [
  for (final e in episodes)
    EpisodePickerItem(id: e, label: 'Episode $e', watched: watched.contains(e)),
];

bool _sameEpisodeIds(List<EpisodePickerItem> a, List<EpisodePickerItem> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i].id != b[i].id) return false;
  }
  return true;
}

class EpisodePicker extends StatefulWidget {
  final List<EpisodePickerItem> items;
  final String? currentId;
  final ValueChanged<String> onSelect;
  final ValueChanged<(int start, int end)>? onVisibleRangeChange;
  final String title;
  final Widget? header;

  const EpisodePicker({
    super.key,
    required this.items,
    required this.onSelect,
    this.currentId,
    this.onVisibleRangeChange,
    this.title = 'Episodes',
    this.header,
  });

  @override
  State<EpisodePicker> createState() => _EpisodePickerState();
}

class _EpisodePickerState extends State<EpisodePicker> {
  static const _pageSize = 100;
  final _activeKey = GlobalKey();
  final _scroll = ScrollController();
  int _range = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<(int, int)> get _ranges {
    final total = widget.items.length;
    if (total <= _pageSize) return const [];
    return [
      for (var i = 0; i < total; i += _pageSize)
        (i + 1, (i + _pageSize) > total ? total : i + _pageSize),
    ];
  }

  List<EpisodePickerItem> get _visible {
    final ranges = _ranges;
    if (ranges.isEmpty) return widget.items;
    final r = ranges[_range.clamp(0, ranges.length - 1)];
    return widget.items.sublist(r.$1 - 1, r.$2);
  }

  @override
  void initState() {
    super.initState();
    _syncRange();
  }

  @override
  void didUpdateWidget(covariant EpisodePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.currentId != widget.currentId ||
        !_sameEpisodeIds(oldWidget.items, widget.items)) {
      _syncRange();
    }
  }

  void _syncRange() {
    final cur = widget.currentId;
    var idx = -1;
    for (var i = 0; i < widget.items.length; i++) {
      if (widget.items[i].id == cur) {
        idx = i;
        break;
      }
    }
    if (idx >= 0) _range = idx ~/ _pageSize;
    _scrollToActiveSoon();
    _notifyRange();
  }

  void _notifyRange() {
    final callback = widget.onVisibleRangeChange;
    if (callback == null || widget.items.isEmpty) return;
    final ranges = _ranges;
    final range = ranges.isEmpty
        ? (1, widget.items.length)
        : ranges[_range.clamp(0, ranges.length - 1)];
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) callback(range);
    });
  }

  void _scrollToActiveSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cur = widget.currentId;
      final idx = _visible.indexWhere((e) => e.id == cur);
      if (_scroll.hasClients) {
        final target = idx < 0
            ? 0.0
            : (idx *
                      _scroll.position.maxScrollExtent /
                      (_visible.length - 1).clamp(1, 1 << 30))
                  .clamp(0.0, _scroll.position.maxScrollExtent);
        _scroll.jumpTo(target);
      }
      if (idx < 0) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final ctx = _activeKey.currentContext;
        if (ctx == null) return;
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.5,
          duration: const Duration(milliseconds: 250),
        );
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ranges = _ranges;
    final items = _visible;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.header != null) ...[
                widget.header!,
                const SizedBox(height: 10),
              ],
              SectionHeader(
                widget.title,
                trailing: Text(
                  '${widget.items.length}',
                  style: TextStyle(color: scheme.onSurfaceVariant),
                ),
              ),
              if (ranges.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (var i = 0; i < ranges.length; i++)
                      _RangeChip(
                        label: '${ranges[i].$1}-${ranges[i].$2}',
                        active: i == _range,
                        onTap: () {
                          setState(() => _range = i);
                          _scrollToActiveSoon();
                          _notifyRange();
                        },
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Expanded(
          child: items.isEmpty
              ? const EmptyState(
                  icon: Icons.tv_outlined,
                  message: 'No episodes',
                )
              : ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.only(bottom: 8),
                  itemCount: items.length,
                  itemBuilder: (_, i) => _item(items[i]),
                ),
        ),
      ],
    );
  }

  Widget _item(EpisodePickerItem item) {
    final scheme = Theme.of(context).colorScheme;
    final isCurrent = item.id == widget.currentId;
    final isWatched = item.watched;
    final hasThumb = item.thumbnail != null && item.thumbnail!.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Semantics(
        button: true,
        label:
            '${item.label}${isWatched ? ', watched' : ''}${isCurrent ? ', current' : ''}',
        child: Material(
          color: isCurrent
              ? scheme.primary.withValues(alpha: 0.12)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.35),
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: BorderSide(
              color: isCurrent
                  ? scheme.primary.withValues(alpha: 0.45)
                  : Colors.transparent,
            ),
          ),
          child: InkWell(
            key: isCurrent ? _activeKey : null,
            onTap: () => widget.onSelect(item.id),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              child: Row(
                children: [
                  if (hasThumb)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: SizedBox(
                        width: 76,
                        child: AspectRatio(
                          aspectRatio: 16 / 9,
                          child: DangoImage(
                            item.thumbnail,
                            cacheWidth: 152,
                            placeholderIcon: Icons.tv_outlined,
                          ),
                        ),
                      ),
                    )
                  else
                    Icon(
                      isWatched
                          ? Icons.check_circle
                          : (isCurrent
                                ? Icons.play_circle
                                : Icons.play_circle_outline),
                      size: 18,
                      color: isCurrent
                          ? scheme.primary
                          : (isWatched
                                ? scheme.primary.withValues(alpha: 0.6)
                                : scheme.onSurfaceVariant),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: isWatched && !isCurrent
                                ? scheme.onSurfaceVariant
                                : scheme.onSurface,
                          ),
                        ),
                        if (item.sublabel != null && item.sublabel!.isNotEmpty)
                          Text(
                            item.sublabel!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (isWatched)
                    Padding(
                      padding: const EdgeInsets.only(left: 8),
                      child: Text(
                        'Watched',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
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
}

class _RangeChip extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _RangeChip({
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? scheme.primary.withValues(alpha: 0.15)
              : scheme.surfaceContainerHighest.withValues(alpha: 0.4),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active
                ? scheme.primary.withValues(alpha: 0.5)
                : scheme.outlineVariant.withValues(alpha: 0.4),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: active ? scheme.primary : scheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
