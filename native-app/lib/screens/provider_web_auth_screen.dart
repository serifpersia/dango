import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_platform_interface/webview_flutter_platform_interface.dart';

typedef ProviderWebAuthResult = ({String cookie, String ua});

class ProviderWebAuthScreen extends StatefulWidget {
  final String title;
  final String siteUrl;
  final String cookieName;
  final String previousCookie;

  const ProviderWebAuthScreen({
    super.key,
    required this.title,
    required this.siteUrl,
    required this.cookieName,
    this.previousCookie = '',
  });

  @override
  State<ProviderWebAuthScreen> createState() => _ProviderWebAuthScreenState();
}

class _ProviderWebAuthScreenState extends State<ProviderWebAuthScreen> {
  static const _channel = MethodChannel('dango/cookies');

  late final AndroidWebViewController _controller;
  late final AndroidWebViewWidget _webView;
  Timer? _pollTimer;
  String _currentUrl = '';
  bool _checking = false;
  bool _completed = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.siteUrl;
    _controller = AndroidWebViewController(
      AndroidWebViewControllerCreationParams(),
    )..setJavaScriptMode(JavaScriptMode.unrestricted);

    final nav = AndroidNavigationDelegate(
      AndroidNavigationDelegateCreationParams.fromPlatformNavigationDelegateCreationParams(
        const PlatformNavigationDelegateCreationParams(),
      ),
    );
    nav.setOnPageFinished((url) {
      _currentUrl = url;
      _tryCaptureCookie();
    });
    nav.setOnUrlChange((change) {
      final url = change.url;
      if (url != null && url.isNotEmpty) {
        _currentUrl = url;
      }
    });
    _controller.setPlatformNavigationDelegate(nav);

    _webView = AndroidWebViewWidget(
      AndroidWebViewWidgetCreationParams(
        controller: _controller,
        displayWithHybridComposition: true,
      ),
    );

    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    if (!mounted) return;
    await _controller.loadRequest(
      LoadRequestParams(uri: Uri.parse(widget.siteUrl)),
    );
    if (!mounted) return;
    setState(() => _ready = true);
    _pollTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _tryCaptureCookie(),
    );
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  List<(String, String)> _cookieParts(String raw) {
    final parts = <(String, String)>[];
    for (final part in raw.split(';')) {
      final trimmed = part.trim();
      final idx = trimmed.indexOf('=');
      if (idx <= 0) continue;
      final name = trimmed.substring(0, idx).trim();
      final value = trimmed.substring(idx + 1).trim();
      if (name.isNotEmpty && value.isNotEmpty) parts.add((name, value));
    }
    return parts;
  }

  String? _expectedValueOf(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.contains('=')) return trimmed;
    for (final (name, value) in _cookieParts(trimmed)) {
      if (name == widget.cookieName) return value;
    }
    return null;
  }

  String? _selectCookie(String raw, {required bool allowPrevious}) {
    final parts = _cookieParts(raw);
    if (parts.isEmpty) return null;
    final expected = parts.where((p) => p.$1 == widget.cookieName).toList();
    final waf = parts.where((p) => p.$1.toLowerCase().contains('waf')).toList();
    final selected = <String>[];
    final names = <String>{};
    for (final part in [...expected, ...waf]) {
      if (names.add(part.$1)) selected.add('${part.$1}=${part.$2}');
    }
    if (selected.isEmpty) return null;
    if (!allowPrevious) {
      final current = expected.isNotEmpty ? expected.first.$2 : null;
      if (current == null) return null;
      if (current == _expectedValueOf(widget.previousCookie)) return null;
    }
    return selected.join('; ');
  }

  Set<String> _candidateUrls() {
    final urls = <String>{
      if (_currentUrl.isNotEmpty) _currentUrl,
      widget.siteUrl,
    };
    for (final raw in [widget.siteUrl, _currentUrl]) {
      final uri = Uri.tryParse(raw);
      if (uri == null || uri.host.isEmpty) continue;
      urls.add('${uri.scheme}://${uri.host}/');
      if (uri.host.startsWith('www.')) {
        urls.add('${uri.scheme}://${uri.host.substring(4)}/');
      }
    }
    return urls;
  }

  Future<({String? cookie, String rawCookies, List<String> seenNames})>
  _readCookieForUrls({required bool allowPrevious}) async {
    final seenNames = <String>{};
    String firstNonEmptyRaw = '';
    for (final url in _candidateUrls()) {
      try {
        final raw = await _channel.invokeMethod<String>('getCookies', {
          'url': url,
        });
        final str = (raw ?? '').trim();
        if (str.isNotEmpty) {
          if (firstNonEmptyRaw.isEmpty) firstNonEmptyRaw = str;
          for (final part in str.split(';')) {
            final idx = part.indexOf('=');
            if (idx > 0) seenNames.add(part.substring(0, idx).trim());
          }
        }
        final found = _selectCookie(str, allowPrevious: allowPrevious);
        if (found != null) {
          return (
            cookie: found,
            rawCookies: str,
            seenNames: seenNames.toList(),
          );
        }
      } catch (_) {}
    }
    return (
      cookie: null,
      rawCookies: firstNonEmptyRaw,
      seenNames: seenNames.toList(),
    );
  }

  Future<String> _readUserAgent() async {
    try {
      final raw = await _controller.runJavaScriptReturningResult(
        'navigator.userAgent',
      );
      if (raw is String && raw.isNotEmpty) {
        if (raw.startsWith('"') && raw.endsWith('"')) {
          final decoded = jsonDecode(raw);
          if (decoded is String && decoded.isNotEmpty) return decoded;
        }
        return raw;
      }
    } catch (_) {}
    try {
      final fallback = await _channel.invokeMethod<String>(
        'getDefaultUserAgent',
      );
      if (fallback != null && fallback.isNotEmpty) return fallback;
    } catch (_) {}
    return '';
  }

  Future<void> _tryCaptureCookie({bool notifyIfMissing = false}) async {
    if (_checking || _completed || !mounted) return;
    _checking = true;
    try {
      final res = await _readCookieForUrls(allowPrevious: notifyIfMissing);
      final cookie = res.cookie;
      if (cookie == null) {
        if (notifyIfMissing && mounted) {
          final found = res.seenNames.isEmpty
              ? 'none'
              : res.seenNames.join(', ');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Cookie (${widget.cookieName}) not detected. Found: $found',
              ),
            ),
          );
        }
        return;
      }
      final ua = await _readUserAgent();
      if (!mounted || _completed) return;
      _completed = true;
      _pollTimer?.cancel();
      Navigator.of(context)
          .pop<ProviderWebAuthResult>((cookie: cookie, ua: ua));
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title, style: const TextStyle(fontSize: 16)),
            Text(
              'Complete the check to capture ${widget.cookieName}',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Reload',
            onPressed: () => _controller.reload(),
            icon: const Icon(Icons.refresh),
          ),
          TextButton(
            onPressed: () => _tryCaptureCookie(notifyIfMissing: true),
            child: const Text('Done'),
          ),
        ],
      ),
      body: _ready
          ? SafeArea(child: _webView.build(context))
          : const Center(child: CircularProgressIndicator()),
    );
  }
}
