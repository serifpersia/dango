import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../widgets/common.dart';
import 'anime_detail_screen.dart';

const _seasons = ['winter', 'spring', 'summer', 'fall'];
const _seasonLabels = {
  'winter': 'Winter',
  'spring': 'Spring',
  'summer': 'Summer',
  'fall': 'Fall',
};
const _monthLabels = [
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
const _weekdayLabels = [
  'Sunday',
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
];
const _formatLabels = {
  'TV': 'TV Series',
  'TV_SHORT': 'TV Short',
  'MOVIE': 'Movie',
  'SPECIAL': 'Special',
  'OVA': 'OVA',
  'ONA': 'ONA',
  'MUSIC': 'Music',
};

class InsightsRecapScreen extends StatefulWidget {
  final int initialYear;
  final String? initialSeason;

  const InsightsRecapScreen({
    super.key,
    required this.initialYear,
    this.initialSeason,
  });

  @override
  State<InsightsRecapScreen> createState() => _InsightsRecapScreenState();
}

class _InsightsRecapScreenState extends State<InsightsRecapScreen> {
  late int year;
  String? season;
  bool loading = true;
  String? error;
  Map<String, dynamic> data = const {};
  List<int> years = const [];
  int _request = 0;

  @override
  void initState() {
    super.initState();
    year = widget.initialYear;
    season = widget.initialSeason;
    years = ({year, DateTime.now().year}).toList()
      ..sort((a, b) => b.compareTo(a));
    _load();
  }

  Future<void> _load() async {
    final request = ++_request;
    final targetYear = year;
    final targetSeason = season;
    setState(() {
      loading = true;
      error = null;
      data = const {};
    });
    try {
      final result = await DangoApi.I.insightsRecap(
        year: targetYear,
        season: targetSeason,
      );
      if (!mounted || request != _request) return;
      final available =
          (result['availableYears'] as List?)
              ?.whereType<num>()
              .map((e) => e.toInt())
              .toList() ??
          const <int>[];
      final merged = <int>{
        ...available,
        targetYear,
        DateTime.now().year,
      }.toList()..sort((a, b) => b.compareTo(a));
      setState(() {
        data = result;
        years = merged;
        loading = false;
      });
      if (result['hasData'] == true) {
        DangoApi.I
            .dismissRecap(year: targetYear, season: targetSeason)
            .catchError((_) {});
      }
    } on ApiException catch (e) {
      if (e.isLanAuth || e.isProfileAuth) rethrow;
      if (mounted && request == _request) {
        setState(() {
          error = e.message;
          loading = false;
        });
      }
    } catch (e) {
      if (mounted && request == _request) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  void _changeYear(int? value) {
    if (value == null || value == year) return;
    setState(() => year = value);
    _load();
  }

  void _changeSeason(String? value) {
    if (value == null) return;
    final next = value == 'year' ? null : value;
    if (next == season) return;
    setState(() => season = next);
    _load();
  }

  Future<void> _openShow(Map<String, dynamic> show) async {
    final id = '${show['id'] ?? ''}';
    if (id.isEmpty) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AnimeDetailScreen(
          show: Show(
            id: id,
            name: '${show['name'] ?? ''}',
            englishName: show['englishName']?.toString(),
            nativeName: show['nativeName']?.toString(),
            thumbnail: show['thumbnail']?.toString(),
            type: '${show['type'] ?? 'TV'}',
            isAdult: show['isAdult'] == true,
          ),
        ),
      ),
    );
    if (mounted) await _load();
  }

  List<Map<String, dynamic>> _maps(String key) =>
      (data[key] as List?)
          ?.whereType<Map>()
          .map((e) => Map<String, dynamic>.from(e))
          .toList() ??
      const [];

  num _number(String key) => (data[key] as num?) ?? 0;

  static String _fmtDuration(num? raw) {
    final seconds = (raw ?? 0).toDouble();
    if (seconds <= 0) return '0m';
    final hours = seconds / 3600;
    if (hours >= 10) return '${hours.round()}h';
    if (hours >= 1) return '${hours.toStringAsFixed(1)}h';
    return '${(seconds / 60).round()}m';
  }

  static String _isoDate(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-'
      '${date.month.toString().padLeft(2, '0')}-'
      '${date.day.toString().padLeft(2, '0')}';

  static String _fmtDate(String iso) {
    final date = DateTime.tryParse(iso);
    if (date == null) return iso;
    return '${_monthLabels[date.month - 1]} ${date.day}, ${date.year}';
  }

  static String _fmtHour(int hour) {
    final h = hour % 12 == 0 ? 12 : hour % 12;
    return '$h${hour < 12 ? 'am' : 'pm'}';
  }

  static String _monthLabel(String raw) {
    final index = int.tryParse(raw);
    if (index == null || index < 1 || index > 12) return raw;
    return _monthLabels[index - 1];
  }

  static String _monthLabelFit(String raw, bool short) {
    final label = _monthLabel(raw);
    return short && label.isNotEmpty ? label.substring(0, 1) : label;
  }

  static String _formatLabel(String type) =>
      _formatLabels[type] ?? (type.isEmpty ? 'Other' : type);

  String get _rangeLabel {
    final start = DateTime.tryParse('${data['startDate'] ?? ''}');
    final end = DateTime.tryParse('${data['endDate'] ?? ''}');
    if (start == null || end == null) return '';
    final last = end.subtract(const Duration(days: 1));
    return '${_fmtDate(_isoDate(start))} - ${_fmtDate(_isoDate(last))}';
  }

  String get _heroTitle {
    final label = '${data['label'] ?? ''}';
    return data['kind'] == 'year' ? label : '$label in anime';
  }

  Color _accent(ColorScheme scheme, int index) {
    final hsl = HSLColor.fromColor(scheme.primary);
    return hsl.withHue((hsl.hue + index * 36) % 360).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final title = data.isEmpty ? 'Recap' : '${data['label'] ?? 'Recap'} Recap';
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: LayoutBuilder(
        builder: (context, viewport) {
          if (loading) return const DetailSkeleton();
          if (error != null) return ErrorRetry(error!, onRetry: _load);
          final hPad = viewport.maxWidth >= Breakpoints.desktop ? 24.0 : 16.0;
          return RefreshIndicator(
            onRefresh: _load,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.fromLTRB(hPad, 16, hPad, 32),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _controls(scheme),
                      const SizedBox(height: 16),
                      if (data.isEmpty)
                        const EmptyState(
                          icon: Icons.auto_awesome,
                          message: 'No recap available',
                          hint: 'Pick another year or season to view a recap.',
                        )
                      else if (data['hasData'] != true) ...[
                        _hero(scheme),
                        const SizedBox(height: 16),
                        const EmptyState(
                          icon: Icons.history,
                          message: 'Nothing to recap yet',
                          hint: 'Watch a few episodes in this period and come back to see your stats.',
                        ),
                      ] else ...[
                        _hero(scheme),
                        const SizedBox(height: 18),
                        _stats(scheme),
                        const SizedBox(height: 18),
                        _mainSections(scheme),
                        const SizedBox(height: 18),
                        _monthlyPanel(scheme),
                        const SizedBox(height: 18),
                        _highlights(scheme),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _controls(ColorScheme scheme) => Row(
    children: [
      Expanded(
        child: Text(
          'Browse recaps',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleMedium
              ?.copyWith(fontWeight: FontWeight.w800),
        ),
      ),
      _dropdownShell(
        scheme,
        DropdownButton<int>(
          value: year,
          isDense: true,
          dropdownColor: scheme.surfaceContainerHigh,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          items: [
            for (final y in years)
              DropdownMenuItem(value: y, child: Text('$y')),
          ],
          onChanged: _changeYear,
        ),
      ),
      const SizedBox(width: 8),
      _dropdownShell(
        scheme,
        DropdownButton<String>(
          value: season ?? 'year',
          isDense: true,
          dropdownColor: scheme.surfaceContainerHigh,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
          items: [
            const DropdownMenuItem(value: 'year', child: Text('Yearly')),
            for (final s in _seasons)
              DropdownMenuItem(value: s, child: Text(_seasonLabels[s] ?? s)),
          ],
          onChanged: _changeSeason,
        ),
      ),
    ],
  );

  Widget _dropdownShell(ColorScheme scheme, Widget child) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: scheme.outlineVariant.withValues(alpha: .35)),
    ),
    child: DropdownButtonHideUnderline(child: child),
  );

  Widget _hero(ColorScheme scheme) {
    final isYear = data['kind'] == 'year';
    final hasData = data['hasData'] == true;
    final persona = '${data['persona'] ?? 'Anime Fan'}';
    final totalSeconds = _number('totalSeconds');
    final episodes = _number('totalEpisodes').toInt();
    final shows = _number('totalShows').toInt();
    final activeDays = _number('activeDays').toInt();
    final eyebrow = isYear
        ? 'YEARLY RECAP'
        : '${(_seasonLabels[season ?? 'fall'] ?? 'Seasonal').toUpperCase()} RECAP';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: .35)),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            scheme.primary.withValues(alpha: .22),
            scheme.surfaceContainerLow,
            scheme.surfaceContainerLow,
          ],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.auto_awesome, size: 15, color: scheme.primary),
                  const SizedBox(width: 6),
                  Text(
                    eyebrow,
                    style: TextStyle(
                      color: scheme.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
              ),
              Text(
                _rangeLabel,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            _heroTitle,
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 8),
          if (hasData) ...[
            Text.rich(
              TextSpan(
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 14,
                  height: 1.5,
                ),
                children: [
                  const TextSpan(text: 'You were '),
                  TextSpan(
                    text: persona,
                    style: TextStyle(
                      color: scheme.onSurface,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  TextSpan(
                    text:
                        ' - ${_fmtDuration(totalSeconds)} across $episodes '
                        '${episodes == 1 ? 'episode' : 'episodes'} and $shows '
                        '${shows == 1 ? 'show' : 'shows'}.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Divider(color: scheme.outlineVariant.withValues(alpha: .3)),
            const SizedBox(height: 14),
            Wrap(
              spacing: 28,
              runSpacing: 14,
              children: [
                _heroStat(scheme, _fmtDuration(totalSeconds), 'Watch time'),
                _heroStat(scheme, '$episodes', 'Episodes'),
                _heroStat(scheme, '$shows', 'Shows'),
                _heroStat(scheme, '$activeDays', 'Active days'),
              ],
            ),
          ] else
            Text(
              'No watch activity in this period yet. Pick another season or year to see a recap.',
              style: TextStyle(
                color: scheme.onSurfaceVariant,
                fontSize: 14,
                height: 1.5,
              ),
            ),
        ],
      ),
    );
  }

  Widget _heroStat(ColorScheme scheme, String value, String label) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        value,
        style: TextStyle(
          color: scheme.onSurface,
          fontSize: 22,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
          height: 1.1,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        label.toUpperCase(),
        style: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: 10,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
        ),
      ),
    ],
  );

  Widget _stats(ColorScheme scheme) {
    final items = [
      (
        _fmtDuration(_number('totalSeconds')),
        'Watch Time',
        Icons.schedule,
        _accent(scheme, 0),
      ),
      (
        '${_number('totalEpisodes').toInt()}',
        'Episodes',
        Icons.play_arrow_rounded,
        _accent(scheme, 1),
      ),
      (
        '${_number('completedShows').toInt()}',
        'Completed Shows',
        Icons.live_tv,
        _accent(scheme, 2),
      ),
      (
        '${_number('longestStreak').toInt()}d',
        'Longest Streak',
        Icons.local_fire_department,
        _accent(scheme, 3),
      ),
    ];
    return LayoutBuilder(
      builder: (context, cons) {
        final cols = cons.maxWidth >= 840
            ? 4
            : cons.maxWidth >= 480
            ? 2
            : 1;
        const gap = 10.0;
        final width = (cons.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final item in items)
              SizedBox(
                width: width,
                child: _statCard(scheme, item.$1, item.$2, item.$3, item.$4),
              ),
          ],
        );
      },
    );
  }

  Widget _statCard(
    ColorScheme scheme,
    String value,
    String label,
    IconData icon,
    Color color,
  ) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: scheme.outlineVariant.withValues(alpha: .25)),
    ),
    child: Row(
      children: [
        Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: color.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                  height: 1.15,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _panelHeader(ColorScheme scheme, String title, IconData icon) => Row(
    children: [
      Icon(icon, size: 18, color: scheme.primary),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
      ),
    ],
  );

  Widget _mainSections(ColorScheme scheme) => LayoutBuilder(
    builder: (context, cons) {
      final shows = _topShowsPanel(scheme);
      final side = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _genresPanel(scheme),
          const SizedBox(height: 12),
          _formatsPanel(scheme),
        ],
      );
      if (cons.maxWidth >= 860) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 11, child: shows),
            const SizedBox(width: 12),
            Expanded(flex: 9, child: side),
          ],
        );
      }
      return Column(children: [shows, const SizedBox(height: 12), side]);
    },
  );

  Widget _topShowsPanel(ColorScheme scheme) {
    final limit = data['kind'] == 'year' ? 10 : 5;
    final shows = _maps('topShows').take(limit).toList();
    return DangoPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader(scheme, 'Top Shows', Icons.star_outline),
          const SizedBox(height: 8),
          if (shows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Text(
                'No eligible shows to show here.',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
              ),
            )
          else
            for (var i = 0; i < shows.length; i++) ...[
              _showRow(scheme, shows[i], i + 1),
              if (i != shows.length - 1)
                Divider(
                  height: 1,
                  color: scheme.outlineVariant.withValues(alpha: .2),
                ),
            ],
        ],
      ),
    );
  }

  Widget _showRow(ColorScheme scheme, Map<String, dynamic> show, int rank) {
    final episodes = ((show['episodes'] as num?) ?? 0).toInt();
    final status = show['status']?.toString();
    final meta =
        '$episodes ${episodes == 1 ? 'episode' : 'episodes'} - '
        '${_fmtDuration((show['seconds'] as num?) ?? 0)}'
        '${status != null && status.isNotEmpty ? ' - $status' : ''}';
    final title = TitlePrefs.display(
      '${show['name'] ?? ''}',
      show['nativeName']?.toString(),
      show['englishName']?.toString(),
    );
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => _openShow(show),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: Text(
                '$rank',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: scheme.onSurfaceVariant,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: DangoImage(
                show['thumbnail']?.toString(),
                width: 44,
                height: 60,
                cacheWidth: 120,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                      height: 1.25,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: scheme.onSurfaceVariant,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _genresPanel(ColorScheme scheme) {
    final genres = _maps('topGenres');
    final maxSeconds = genres.fold<double>(
      0,
      (max, g) => ((g['seconds'] as num?)?.toDouble() ?? 0) > max
          ? (g['seconds'] as num).toDouble()
          : max,
    );
    return DangoPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader(scheme, 'Top Genres', Icons.category_outlined),
          const SizedBox(height: 14),
          if (genres.isEmpty)
            Text(
              'No genre data for this period.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            )
          else
            for (final genre in genres) ...[
              _barRow(
                scheme,
                '${genre['name'] ?? ''}',
                '${_fmtDuration((genre['seconds'] as num?) ?? 0)} - '
                    '${((genre['episodes'] as num?) ?? 0).toInt()} ep',
                maxSeconds > 0
                    ? (((genre['seconds'] as num?)?.toDouble() ?? 0) /
                              maxSeconds)
                          .clamp(0.04, 1.0)
                    : 0.0,
              ),
              if (genre != genres.last) const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }

  Widget _formatsPanel(ColorScheme scheme) {
    final formats = _maps('formats');
    final maxSeconds = formats.fold<double>(
      0,
      (max, f) => ((f['seconds'] as num?)?.toDouble() ?? 0) > max
          ? (f['seconds'] as num).toDouble()
          : max,
    );
    return DangoPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _panelHeader(scheme, 'Format Mix', Icons.layers_outlined),
          const SizedBox(height: 14),
          if (formats.isEmpty)
            Text(
              'No format data for this period.',
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
            )
          else
            for (final format in formats) ...[
              _barRow(
                scheme,
                _formatLabel('${format['type'] ?? ''}'),
                '${((format['episodes'] as num?) ?? 0).toInt()} ep - '
                '${_fmtDuration((format['seconds'] as num?) ?? 0)}',
                maxSeconds > 0
                    ? (((format['seconds'] as num?)?.toDouble() ?? 0) /
                              maxSeconds)
                          .clamp(0.04, 1.0)
                    : 0.0,
              ),
              if (format != formats.last) const SizedBox(height: 12),
            ],
        ],
      ),
    );
  }

  Widget _barRow(
    ColorScheme scheme,
    String label,
    String value,
    double ratio,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            value,
            style: TextStyle(
              color: scheme.onSurfaceVariant,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
      const SizedBox(height: 6),
      ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: LinearProgressIndicator(
          value: ratio.clamp(0.0, 1.0),
          minHeight: 8,
          backgroundColor: scheme.surfaceContainerHighest,
          valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
        ),
      ),
    ],
  );

  Widget _monthlyPanel(ColorScheme scheme) {
    final monthly = _maps('monthly');
    final maxSeconds = monthly.fold<double>(
      0,
      (max, m) => ((m['seconds'] as num?)?.toDouble() ?? 0) > max
          ? (m['seconds'] as num).toDouble()
          : max,
    );
    return DangoPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bar_chart, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Monthly Activity',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
              Text(
                'Watch time by month',
                style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, cons) {
              final count = monthly.length;
              final columnWidth = count > 0
                  ? (cons.maxWidth - count * 3) / count
                  : cons.maxWidth;
              final shortLabels =
                  count > 3 &&
                  columnWidth < 30 * MediaQuery.textScalerOf(context).scale(1);
              return SizedBox(
                height: 190,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final month in monthly)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1.5),
                          child: Column(
                            children: [
                              SizedBox(
                                height: 16,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    (month['seconds'] as num?) != null &&
                                            ((month['seconds'] as num)
                                                    .toDouble() >
                                                0)
                                        ? _fmtDuration(month['seconds'] as num?)
                                        : '',
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Expanded(
                                child: LayoutBuilder(
                                  builder: (context, cons) {
                                    final seconds =
                                        (month['seconds'] as num?)
                                            ?.toDouble() ??
                                        0;
                                    final height = seconds > 0 && maxSeconds > 0
                                        ? (cons.maxHeight *
                                                  seconds /
                                                  maxSeconds)
                                              .clamp(4.0, cons.maxHeight)
                                        : 2.0;
                                    return Align(
                                      alignment: Alignment.bottomCenter,
                                      child: ConstrainedBox(
                                        constraints: const BoxConstraints(
                                          maxWidth: 34,
                                        ),
                                        child: Container(
                                          width: double.infinity,
                                          height: height,
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                const BorderRadius.vertical(
                                                  top: Radius.circular(6),
                                                  bottom: Radius.circular(2),
                                                ),
                                            gradient: LinearGradient(
                                              begin: Alignment.bottomCenter,
                                              end: Alignment.topCenter,
                                              colors: [
                                                scheme.primary,
                                                scheme.secondary,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 5),
                              SizedBox(
                                height: 14,
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _monthLabelFit(
                                      '${month['month'] ?? ''}',
                                      shortLabels,
                                    ),
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _highlights(ColorScheme scheme) {
    final busiest = data['busiestDay'] is Map
        ? Map<String, dynamic>.from(data['busiestDay'] as Map)
        : null;
    final weekday = (data['favoriteWeekday'] as num?)?.toInt();
    final hour = (data['favoriteHour'] as num?)?.toInt();
    final favorite = weekday != null && hour != null
        ? '${_weekdayLabels[weekday.clamp(0, 6)]} ${_fmtHour(hour)}'
        : '-';
    final pop = _number('popularityScore').toInt();
    final totalShows = _number('totalShows').toInt();
    final cards = [
      (
        Icons.person_outline,
        'YOUR PERSONA',
        '${data['persona'] ?? 'Anime Fan'}',
        '',
      ),
      (
        Icons.local_fire_department_outlined,
        'BUSIEST DAY',
        busiest != null ? _fmtDate('${busiest['day'] ?? ''}') : '-',
        busiest != null
            ? '${((busiest['count'] as num?) ?? 0).toInt()} '
                  '${((busiest['count'] as num?) ?? 0).toInt() == 1 ? 'episode' : 'episodes'}'
            : 'No activity',
      ),
      (Icons.schedule, 'FAVORITE TIME', favorite, 'Most common watch window'),
      (
        Icons.timelapse,
        'AVERAGE SESSION',
        '${_number('avgSessionMinutes').toInt()}m',
        '${_number('activeDays').toInt()} active days',
      ),
      (
        Icons.star_outline,
        'MAINSTREAM SCORE',
        '$pop/10',
        pop >= 8
            ? 'Watching the hits'
            : pop >= 5
            ? 'A balanced mix'
            : 'Deep in the hidden gems',
      ),
      (
        Icons.task_alt,
        'SHOWS COMPLETED',
        '${_number('completedShows').toInt()}',
        'Out of $totalShows ${totalShows == 1 ? 'show' : 'shows'} watched',
      ),
    ];
    return LayoutBuilder(
      builder: (context, cons) {
        final cols = cons.maxWidth >= 820
            ? 3
            : cons.maxWidth >= 520
            ? 2
            : 1;
        const gap = 10.0;
        final width = (cons.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final card in cards)
              SizedBox(
                width: width,
                child: _highlightCard(
                  scheme,
                  card.$1,
                  card.$2,
                  card.$3,
                  card.$4,
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _highlightCard(
    ColorScheme scheme,
    IconData icon,
    String label,
    String value,
    String sub,
  ) => Container(
    width: double.infinity,
    constraints: const BoxConstraints(minHeight: 112),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: scheme.outlineVariant.withValues(alpha: .25)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 34,
          height: 34,
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: scheme.primary.withValues(alpha: .14),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 18, color: scheme.primary),
        ),
        Text(
          label,
          style: TextStyle(
            color: scheme.onSurfaceVariant,
            fontSize: 10,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.8,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: scheme.onSurface,
            fontSize: 16,
            fontWeight: FontWeight.w800,
            height: 1.25,
          ),
        ),
        if (sub.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            sub,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
          ),
        ],
      ],
    ),
  );
}
