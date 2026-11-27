import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../screens/anime_detail_screen.dart';
import '../screens/tv_detail_screen.dart';

class ShowCard extends StatelessWidget {
  final Show show;
  final String? badge;
  final VoidCallback? onTap;
  final int animationIndex;

  const ShowCard(
    this.show, {
    super.key,
    this.badge,
    this.onTap,
    this.animationIndex = 0,
  });

  @override
  Widget build(BuildContext context) {
    final url = DangoApi.I.imageUrl(show.thumbnail);
    final scheme = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width >= 1024;
    final delay = Duration(milliseconds: (animationIndex.clamp(0, 12)) * 35);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 320) + delay,
      curve: Curves.easeOutCubic,
      builder: (context, t, child) {
        final p =
            ((t * (320 + delay.inMilliseconds) - delay.inMilliseconds) / 320)
                .clamp(0.0, 1.0);
        return Opacity(
          opacity: p,
          child: Transform.translate(
            offset: Offset(0, (1 - p) * 10),
            child: child,
          ),
        );
      },
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap:
            onTap ??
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
                      url.isNotEmpty
                          ? Image.network(
                              url,
                              fit: BoxFit.cover,
                              headers: DangoApi.I.authHeaders,
                              frameBuilder: (context, child, frame, loaded) {
                                if (loaded) return child;
                                return AnimatedOpacity(
                                  opacity: frame == null ? 0 : 1,
                                  duration: const Duration(milliseconds: 260),
                                  curve: Curves.easeOut,
                                  child: child,
                                );
                              },
                              errorBuilder: (_, e, _) {
                                debugPrint('image failed: $url ($e)');
                                return _placeholder(context);
                              },
                            )
                          : _placeholder(context),
                      if (badge != null)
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
                              badge!,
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
          ],
        ),
      ),
    );
  }

  Widget _placeholder(BuildContext context) => Container(
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    child: Center(
      child: Icon(
        Icons.movie,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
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
  final ValueChanged<bool>? onHoverChanged;

  const WheelDragScroll({
    super.key,
    required this.controller,
    required this.child,
    this.onHoverChanged,
  });

  @override
  State<WheelDragScroll> createState() => _WheelDragScrollState();
}

class _WheelDragScrollState extends State<WheelDragScroll> {
  double? _dragStartX;
  double? _dragStartOffset;

  void _scrollBy(double delta) {
    final c = widget.controller;
    if (!c.hasClients) return;
    final target = (c.offset + delta).clamp(0.0, c.position.maxScrollExtent);
    c.animateTo(
      target,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
    );
  }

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
    onEnter: (_) => widget.onHoverChanged?.call(true),
    onExit: (_) => widget.onHoverChanged?.call(false),
    child: Listener(
      onPointerSignal: (e) {
        if (e is PointerScrollEvent) _scrollBy(e.scrollDelta.dy);
      },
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
  final void Function(Show show)? onTap;
  final Widget? controls;
  final ValueChanged<bool>? onHoverChanged;

  const CarouselSection(
    this.title,
    this.shows, {
    super.key,
    this.eyebrow,
    this.loading = false,
    this.error,
    this.emptyMessage = 'Nothing here yet.',
    this.badge,
    this.onTap,
    this.controls,
    this.onHoverChanged,
  });

  @override
  State<CarouselSection> createState() => _CarouselSectionState();
}

class _CarouselSectionState extends State<CarouselSection> {
  final _controller = ScrollController();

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
                  Text(
                    widget.title,
                    style: Theme.of(context).textTheme.titleLarge,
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
          height: cardWidth * 1.5 + (wide ? 46 : 24),
          child: widget.loading
              ? const Center(child: CircularProgressIndicator())
              : widget.error != null
              ? Center(child: Text(widget.error!))
              : widget.shows.isEmpty
              ? Center(child: Text(widget.emptyMessage))
              : WheelDragScroll(
                  controller: _controller,
                  onHoverChanged: widget.onHoverChanged,
                  child: ListView.separated(
                    controller: _controller,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    scrollDirection: Axis.horizontal,
                    itemCount: widget.shows.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 10),
                    itemBuilder: (_, i) => SizedBox(
                      width: cardWidth,
                      child: ShowCard(
                        widget.shows[i],
                        badge: widget.badge?.call(widget.shows[i]),
                        animationIndex: i,
                        onTap: widget.onTap == null
                            ? null
                            : () => widget.onTap!(widget.shows[i]),
                      ),
                    ),
                  ),
                ),
        ),
      ],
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
