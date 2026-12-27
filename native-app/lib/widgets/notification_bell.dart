import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/refresh_bus.dart';
import '../screens/anime_detail_screen.dart';
import '../screens/insights_recap_screen.dart';
import '../screens/tv_detail_screen.dart';
import 'common.dart';

class NotificationBell extends StatefulWidget {
  final AppContentType contentType;

  const NotificationBell({super.key, required this.contentType});

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
  int _count = 0;
  Timer? _pollTimer;
  bool _wasDiscoveryRunning = false;
  bool _checkingStatus = false;

  bool get _isTv => widget.contentType == AppContentType.tv;

  @override
  void initState() {
    super.initState();
    _load();
    _startTimers();
  }

  @override
  void didUpdateWidget(NotificationBell old) {
    super.didUpdateWidget(old);
    if (old.contentType != widget.contentType) {
      _wasDiscoveryRunning = false;
      _load();
      _startTimers();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _startTimers() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(Duration(seconds: _isTv ? 60 : 30), (_) {
      _load();
      if (!_isTv) _checkDiscovery();
    });
  }

  Future<void> _checkDiscovery() async {
    if (_checkingStatus) return;
    _checkingStatus = true;
    try {
      final status = await DangoApi.I.discoveryStatus();
      if (!mounted) return;
      final running = status['running'] == true;
      if (_wasDiscoveryRunning && !running) {
        bumpLibraryRevision();
        _load();
      }
      _wasDiscoveryRunning = running;
    } catch (_) {
    } finally {
      _checkingStatus = false;
    }
  }

  Future<void> _load() async {
    final api = DangoApi.I;
    try {
      final results = await Future.wait([
        _isTv ? api.tvNotifications() : api.notifications(),
        api.systemNotifications(),
      ]);
      if (mounted) {
        setState(
          () => _count =
              (results[0] as List).length + (results[1] as List).length,
        );
      }
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    } catch (_) {}
  }

  Future<void> _open() async {
    if (!_isTv) DangoApi.I.triggerDiscovery().catchError((_) {});
    if (MediaQuery.sizeOf(context).width >= Breakpoints.tablet) {
      await showDialog<void>(
        context: context,
        builder: (_) => Dialog(
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
            child: _NotificationPanel(isTv: _isTv),
          ),
        ),
      );
    } else {
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _NotificationPanel(isTv: _isTv),
      );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: 'Notifications',
      onPressed: _open,
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.08),
      ),
      icon: Badge(
        isLabelVisible: _count > 0,
        textColor: Colors.white,
        textStyle: const TextStyle(fontSize: 11, height: 1),
        padding: const EdgeInsets.symmetric(horizontal: 4),
        label: Text(_count > 9 ? '9+' : '$_count'),
        child: const Icon(Icons.notifications_outlined, color: Colors.white),
      ),
    );
  }
}

class _NotificationPanel extends StatefulWidget {
  final bool isTv;

  const _NotificationPanel({required this.isTv});

  @override
  State<_NotificationPanel> createState() => _NotificationPanelState();
}

class _NotificationPanelState extends State<_NotificationPanel> {
  bool _loading = true;
  String? _error;
  List<AppNotification> _releases = const [];
  List<AppNotification> _info = const [];
  List<SystemNotification> _system = const [];
  int _tab = 0;
  Map<dynamic, dynamic> _status = const {};
  Timer? _statusTimer;
  bool _wasRunning = false;

  @override
  void initState() {
    super.initState();
    _load();
    if (!widget.isTv) {
      _loadStatus();
      _statusTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _loadStatus(),
      );
    }
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadStatus() async {
    try {
      final status = await DangoApi.I.discoveryStatus();
      if (!mounted) return;
      final running = status['running'] == true;
      final finished = _wasRunning && !running;
      final changed =
          finished ||
          running != _wasRunning ||
          _status['state'] != status['state'] ||
          _statusInt(_status['done']) != _statusInt(status['done']) ||
          _statusInt(_status['total']) != _statusInt(status['total']);
      _wasRunning = running;
      if (changed) setState(() => _status = status);
      if (finished) {
        bumpLibraryRevision();
        _load();
      }
    } catch (_) {}
  }

  static int _statusInt(Object? value) =>
      int.tryParse(value?.toString() ?? '') ?? 0;

  String get _statusMessage {
    final running = _status['running'] == true;
    final state = _status['state']?.toString();
    final total = _statusInt(_status['total']);
    final done = _statusInt(_status['done']);
    final lastRunAt = _status['lastRunAt'] == null
        ? null
        : _statusInt(_status['lastRunAt']);
    if (running) {
      if (total > 0) {
        return 'Checking ${done.clamp(0, total)}/$total shows...';
      }
      return 'Checking for new episodes...';
    }
    if (state == 'complete') {
      return 'Discovery complete · checked $total ${total == 1 ? 'show' : 'shows'}';
    }
    if (state == 'empty') return 'No shows set to Watching';
    if (state == 'error') return 'Last check failed · will retry automatically';
    if (lastRunAt != null) {
      final seconds = DateTime.now()
          .difference(DateTime.fromMillisecondsSinceEpoch(lastRunAt * 1000))
          .inSeconds;
      return 'Last checked ${seconds < 1 ? 1 : seconds}s ago';
    }
    return 'Auto-checks every few minutes';
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final api = DangoApi.I;
    try {
      final results = await Future.wait([
        widget.isTv ? api.tvNotifications() : api.notifications(),
        widget.isTv ? api.tvInfoNotifications() : api.infoNotifications(),
        api.systemNotifications(),
      ]);
      if (!mounted) return;
      setState(() {
        _releases = (results[0] as List).cast<AppNotification>();
        _info = (results[1] as List).cast<AppNotification>();
        _system = (results[2] as List).cast<SystemNotification>();
        _loading = false;
      });
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e';
        _loading = false;
      });
    }
  }

  Future<void> _dismiss(AppNotification n) async {
    final api = DangoApi.I;
    try {
      if (n.isTv) {
        final season = n.season ?? 0;
        final episode = n.episode ?? 0;
        if (n.isInfo) {
          await api.dismissTvInfoNotification(n.showId, season, episode);
        } else {
          await api.dismissTvNotification(n.showId, season, episode);
        }
      } else if (n.isInfo) {
        await api.dismissInfoNotification(n.showId, n.episodeNumber ?? '');
      } else {
        await api.dismissNotification(n.showId, n.episodeNumber ?? '');
      }
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    }
    bumpLibraryRevision();
    if (mounted) _load();
  }

  Future<void> _clearAll() async {
    final api = DangoApi.I;
    try {
      if (widget.isTv) {
        if (_tab == 0) {
          await api.clearAllTvNotifications();
        } else {
          await api.clearAllTvInfoNotifications();
        }
      } else {
        if (_tab == 0) {
          await api.clearAllNotifications();
        } else {
          await api.clearAllInfoNotifications();
        }
      }
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    }
    bumpLibraryRevision();
    if (mounted) _load();
  }

  void _open(BuildContext context, AppNotification n) {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(
      MaterialPageRoute(
        builder: (_) => n.isTv
            ? TvDetailScreen(
                show: n.toShow(),
                initialSeason: n.season,
                initialEpisode: n.isInfo ? null : n.episode,
              )
            : AnimeDetailScreen(show: n.toShow()),
      ),
    );
    if (!n.isInfo) _dismiss(n);
  }

  void _showSystem(BuildContext context, SystemNotification s) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.title),
        content: SingleChildScrollView(child: Text(s.message)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _openRecap(BuildContext context, SystemNotification s) async {
    final year = s.year ?? DateTime.now().year;
    try {
      await DangoApi.I.dismissRecap(year: year, season: s.season);
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
    } catch (_) {}
    if (!context.mounted) return;
    final nav = Navigator.of(context);
    nav.pop();
    nav.push(
      MaterialPageRoute(
        builder: (_) =>
            InsightsRecapScreen(initialYear: year, initialSeason: s.season),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final releases = _releases;
    final info = _info;
    final canClear = _tab == 0 ? releases.isNotEmpty : info.isNotEmpty;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notifications',
                          style: theme.textTheme.titleLarge,
                        ),
                        Text(
                          '${releases.length + _info.length + _system.length} updates',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (canClear)
                    TextButton(
                      onPressed: _clearAll,
                      child: const Text('Clear all'),
                    ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(
                    value: 0,
                    label: Text(
                      'Releases${releases.isNotEmpty ? ' (${releases.length})' : ''}',
                    ),
                  ),
                  ButtonSegment(
                    value: 1,
                    label: Text(
                      'Info${info.isNotEmpty ? ' (${info.length})' : ''}',
                    ),
                  ),
                ],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
              ),
            ),
            if (_tab == 0 && !widget.isTv)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _status['running'] == true
                            ? theme.colorScheme.primary
                            : _status['state'] == 'complete'
                            ? theme.colorScheme.tertiary
                            : _status['state'] == 'error'
                            ? theme.colorScheme.error
                            : theme.colorScheme.onSurfaceVariant,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _statusMessage,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading && _releases.isEmpty && _info.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return ErrorRetry(_error!, onRetry: _load);
    }
    if (_tab == 0) {
      if (_releases.isEmpty && _system.isEmpty) {
        return const EmptyState(
          icon: Icons.notifications_none,
          message: 'You’re all caught up',
          hint: 'New episode alerts and app updates will show up here.',
        );
      }
      return ListView(
        padding: const EdgeInsets.only(bottom: 16),
        children: [
          if (_system.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SectionHeader('App updates'),
            ),
            for (final s in _system)
              ListTile(
                leading: Icon(
                  s.isRecap ? Icons.auto_awesome : Icons.info_outline,
                  color: s.isRecap
                      ? Theme.of(context).colorScheme.primary
                      : null,
                ),
                title: Text(s.title),
                subtitle: Text(
                  s.message,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                trailing: s.isRecap
                    ? const Icon(Icons.chevron_right, size: 18)
                    : null,
                onTap: () => s.isRecap
                    ? _openRecap(context, s)
                    : _showSystem(context, s),
              ),
          ],
          if (_releases.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SectionHeader('New episodes'),
            ),
            for (final n in _releases) _tile(context, n),
          ],
        ],
      );
    }
    if (_info.isEmpty) {
      return const EmptyState(
        icon: Icons.schedule,
        message: 'No upcoming episodes',
        hint: 'Next air times for shows you’re watching will appear here.',
      );
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: SectionHeader('Upcoming episodes'),
        ),
        for (final n in _info) _tile(context, n),
      ],
    );
  }

  Widget _tile(BuildContext context, AppNotification n) {
    return ListTile(
      leading: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: DangoImage(n.thumbnail, width: 40, height: 54, cacheWidth: 120),
      ),
      title: Text(n.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        _subtitle(n),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => _open(context, n),
      trailing: IconButton(
        tooltip: 'Dismiss',
        icon: const Icon(Icons.close, size: 18),
        onPressed: () => _dismiss(n),
      ),
    );
  }

  static String _subtitle(AppNotification n) {
    if (n.isInfo) {
      final label = _airsLabel(n.airingAt);
      final body = n.isTv
          ? 'S${n.season}E${n.episode}'
          : 'Episode ${n.episodeNumber}';
      return label.isEmpty ? body : '$body · $label';
    }
    if (n.isTv) {
      if (n.pendingCount > 1) {
        return 'S${n.season}E${n.episode} – S${n.latestSeason}E${n.latestEpisode} (${n.pendingCount} new)';
      }
      return 'New Episode S${n.season}E${n.episode}';
    }
    if (n.pendingCount > 1) {
      final latest =
          n.latestEpisodeNumber ?? '${n.latestEpisode ?? n.episodeNumber}';
      return 'Episode ${n.episodeNumber}/$latest (${n.pendingCount} new)';
    }
    return 'New Episode ${n.episodeNumber}';
  }

  static String _airsLabel(int? airingAt) {
    if (airingAt == null) return '';
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    const days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final d = DateTime.fromMillisecondsSinceEpoch(airingAt * 1000).toLocal();
    final hh = d.hour.toString().padLeft(2, '0');
    final mm = d.minute.toString().padLeft(2, '0');
    return '${days[d.weekday - 1]}, ${months[d.month - 1]} ${d.day}, $hh:$mm';
  }
}
