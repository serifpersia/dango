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

class SubtitleOverlay extends StatefulWidget {
  final VideoPlayerController? controller;
  final SubTrack? track;
  final String? referer;
  final bool visible;
  final SubtitleStyleConfig config;
  final double position;
  const SubtitleOverlay({
    super.key,
    required this.controller,
    required this.track,
    required this.referer,
    required this.visible,
    required this.config,
    required this.position,
  });
  @override
  State<SubtitleOverlay> createState() => _SubtitleOverlayState();
}

class _SubtitleOverlayState extends State<SubtitleOverlay> {
  List<SubtitleCue> _cues = const [];
  String _text = '';
  VideoPlayerController? _attached;
  String? _loadedUrl;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant SubtitleOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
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
    final url = widget.track == null
        ? null
        : DangoApi.I.subtitleUrl(widget.track!.url, referer: widget.referer);
    if (url != _loadedUrl) {
      _loadedUrl = url;
      _load(url);
    }
    if (!widget.visible || widget.track == null) {
      if (_text.isNotEmpty) setState(() => _text = '');
    }
  }

  Future<void> _load(String? proxiedUrl) async {
    if (proxiedUrl == null) {
      if (mounted) {
        setState(() {
          _cues = const [];
          _text = '';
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
          _text = '';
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
            _text = '';
          });
        }
        return;
      } catch (e) {
        debugPrint('[DangoSubOverlay] direct failed: $e');
      }
    }
    if (mounted && _loadedUrl == proxiedUrl) {
      setState(() {
        _cues = const [];
        _text = '';
      });
    }
  }

  void _tick() {
    if (!mounted || !widget.visible || _cues.isEmpty) return;
    final pos = _attached?.value.position ?? Duration.zero;
    String next = '';
    for (final c in _cues) {
      if (pos >= c.start && pos <= c.end) {
        next = c.text;
        break;
      }
      if (c.start > pos) break;
    }
    if (next != _text) setState(() => _text = next);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.visible || _text.trim().isEmpty) return const SizedBox.shrink();
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (_, c) {
          final pad = (c.maxHeight * widget.position.clamp(0.0, 1.0)).clamp(
            0.0,
            c.maxHeight - 24.0,
          );
          final style = widget.config.textStyle;
          return Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.fromLTRB(24, 0, 24, pad),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                color: style.backgroundColor,
                child: Text(
                  _text,
                  textAlign: TextAlign.center,
                  style: style.copyWith(backgroundColor: Colors.transparent),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
