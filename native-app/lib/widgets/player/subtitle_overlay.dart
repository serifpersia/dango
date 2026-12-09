import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';

import '../../core/api.dart';
import '../../core/models.dart';
import 'dango_player_controls.dart' show SubtitleStyleConfig;

class SubtitleCue {
  final Duration start;
  final Duration end;
  final String text;
  const SubtitleCue(this.start, this.end, this.text);
}

List<SubtitleCue> parseSubtitles(String raw) {
  final text = raw.replaceAll('\r\n', '\n').replaceAll('\ufeff', '').trim();
  if (text.startsWith('WEBVTT')) return _parseVtt(text);
  return _parseSrt(text);
}

List<SubtitleCue> _parseVtt(String raw) {
  final blocks = raw.split(RegExp(r'\n\n+'));
  final cues = <SubtitleCue>[];
  for (final b in blocks) {
    final lines = b.split('\n').map((e) => e.trimRight()).toList();
    final ti = lines.indexWhere((l) => l.contains('-->'));
    if (ti < 0) continue;
    final m = RegExp(
      r'(\d{2}:)?(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(\d{2}:)?(\d{2}):(\d{2})[.,](\d{3})',
    ).firstMatch(lines[ti]);
    if (m == null) continue;
    Duration d(String? h, String mm, String ss, String ms) => Duration(
      hours: int.parse(h?.replaceAll(':', '') ?? '0'),
      minutes: int.parse(mm),
      seconds: int.parse(ss),
      milliseconds: int.parse(ms),
    );
    final start = d(m.group(1), m.group(2)!, m.group(3)!, m.group(4)!);
    final end = d(m.group(5), m.group(6)!, m.group(7)!, m.group(8)!);
    final body = lines
        .skip(ti + 1)
        .join('\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\{[^}]+\}'), '')
        .trim();
    if (body.isNotEmpty) cues.add(SubtitleCue(start, end, body));
  }
  return cues;
}

List<SubtitleCue> _parseSrt(String raw) {
  final blocks = raw.split(RegExp(r'\n\n+'));
  final cues = <SubtitleCue>[];
  for (final b in blocks) {
    final lines = b.split('\n').map((e) => e.trimRight()).toList();
    final ti = lines.indexWhere((l) => l.contains('-->'));
    if (ti < 0) continue;
    final m = RegExp(
      r'(\d{2}):(\d{2}):(\d{2})[.,](\d{3})\s*-->\s*(\d{2}):(\d{2}):(\d{2})[.,](\d{3})',
    ).firstMatch(lines[ti]);
    if (m == null) continue;
    Duration d(String hh, String mm, String ss, String ms) => Duration(
      hours: int.parse(hh),
      minutes: int.parse(mm),
      seconds: int.parse(ss),
      milliseconds: int.parse(ms),
    );
    final start = d(m.group(1)!, m.group(2)!, m.group(3)!, m.group(4)!);
    final end = d(m.group(5)!, m.group(6)!, m.group(7)!, m.group(8)!);
    final body = lines
        .skip(ti + 1)
        .join('\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll(RegExp(r'\{[^}]+\}'), '')
        .trim();
    if (body.isNotEmpty) cues.add(SubtitleCue(start, end, body));
  }
  return cues;
}

List<String> activeSubtitleLines(List<SubtitleCue> cues, Duration pos) {
  final active = <String>[];
  for (final c in cues) {
    if (pos >= c.start && pos <= c.end) {
      final text = c.text.trim();
      if (text.isNotEmpty) active.add(text);
    }
    if (c.start > pos) break;
  }
  return active;
}

class SubtitleOverlay extends StatefulWidget {
  final VideoPlayerController? controller;
  final SubTrack? track;
  final String? referer;
  final bool visible;
  final SubtitleStyleConfig config;
  final double position;
  final int delayMs;
  const SubtitleOverlay({
    super.key,
    required this.controller,
    required this.track,
    required this.referer,
    required this.visible,
    required this.config,
    required this.position,
    this.delayMs = 0,
  });
  @override
  State<SubtitleOverlay> createState() => _SubtitleOverlayState();
}

class _SubtitleOverlayState extends State<SubtitleOverlay> {
  List<SubtitleCue> _cues = const [];
  List<String> _lines = const [];
  VideoPlayerController? _attached;
  String? _loadedUrl;
  int _retries = 0;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant SubtitleOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.delayMs != widget.delayMs) _tick();
    _sync();
  }

  @override
  void dispose() {
    _attached?.removeListener(_tick);
    super.dispose();
  }

  void _sync() {
    if (_attached != widget.controller) {
      _attached?.removeListener(_tick);
      _attached = widget.controller;
      _attached?.addListener(_tick);
    }
    final track = widget.track;
    final url = track == null
        ? null
        : DangoApi.I.subtitleUrl(
            track.url,
            referer: track.isOpenSub ? null : widget.referer,
            scrape: track.isOpenSub,
            encoding: track.encoding.isEmpty ? null : track.encoding,
          );
    if (url != _loadedUrl) {
      _loadedUrl = url;
      _retries = 0;
      _load(url);
    }
    if (!widget.visible || widget.track == null) {
      if (_lines.isNotEmpty) setState(() => _lines = const []);
    }
  }

  Future<void> _load(String? proxiedUrl) async {
    if (proxiedUrl == null) {
      if (mounted) {
        setState(() {
          _cues = const [];
          _lines = const [];
        });
      }
      return;
    }
    Future<List<SubtitleCue>> fetch(
      String url,
      Map<String, String> headers,
    ) async {
      final res = await http
          .get(Uri.parse(url), headers: headers)
          .timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) throw Exception('${res.statusCode}');
      return parseSubtitles(utf8.decode(res.bodyBytes, allowMalformed: true));
    }

    try {
      final cues = await fetch(proxiedUrl, DangoApi.I.authHeaders);
      if (mounted && _loadedUrl == proxiedUrl) {
        setState(() {
          _cues = cues;
          _lines = const [];
        });
      }
      return;
    } catch (e) {
      debugPrint('[DangoSubOverlay] proxy failed: $e');
    }
    final raw = widget.track?.url;
    if (raw != null && raw.startsWith('http')) {
      try {
        final cues = await fetch(raw, {
          if (widget.referer != null && widget.referer!.isNotEmpty)
            'Referer': widget.referer!,
          'User-Agent': 'Mozilla/5.0',
        });
        if (mounted && _loadedUrl == proxiedUrl) {
          setState(() {
            _cues = cues;
            _lines = const [];
          });
        }
        return;
      } catch (e) {
        debugPrint('[DangoSubOverlay] direct failed: $e');
      }
    }
    if (mounted && _loadedUrl == proxiedUrl && _retries < 2) {
      _retries++;
      setState(() {
        _cues = const [];
        _lines = const [];
      });
      Future<void>.delayed(const Duration(seconds: 3), () {
        if (mounted && _loadedUrl == proxiedUrl) _load(proxiedUrl);
      });
    } else if (mounted && _loadedUrl == proxiedUrl) {
      setState(() {
        _cues = const [];
        _lines = const [];
      });
    }
  }

  void _tick() {
    if (!mounted || !widget.visible || _cues.isEmpty) return;
    final pos =
        (_attached?.value.position ?? Duration.zero) -
        Duration(milliseconds: widget.delayMs);
    final active = activeSubtitleLines(_cues, pos);
    final changed =
        active.length != _lines.length ||
        active.asMap().entries.any((e) => e.value != _lines[e.key]);
    if (changed) setState(() => _lines = active);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible || _lines.isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (_, c) {
          final pad = (c.maxHeight * widget.position.clamp(0.0, 1.0)).clamp(
            0.0,
            c.maxHeight - 24.0,
          );
          final scale = (c.maxHeight / 720).clamp(0.5, 1.6);
          final base = widget.config.textStyle;
          final style = base.copyWith(
            fontSize: widget.config.fontSize * scale,
            backgroundColor: Colors.transparent,
          );
          final hPad = (c.maxWidth * 0.05).clamp(12.0, 64.0);
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 0, hPad, pad),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.4,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 150),
                  child: Column(
                    key: ValueKey(_lines.join('\n')),
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      for (final line in _lines)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: base.backgroundColor,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              line,
                              textAlign: TextAlign.center,
                              style: style,
                            ),
                          ),
                        ),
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
}
