import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class ApiException implements Exception {
  final int status;
  final String message;
  final String? code;
  final String? provider;

  ApiException(this.status, this.message, [this.code, this.provider]);

  @override
  String toString() => message;

  bool get isLanAuth =>
      code == 'LAN_AUTH_REQUIRED' || message == 'LAN_AUTH_REQUIRED';
  bool get isProfileAuth =>
      code == 'PROFILE_AUTH_REQUIRED' || message == 'PROFILE_AUTH_REQUIRED';
  bool get isProviderAuth => code == 'AUTH_REQUIRED';
}

const _noAvatar = Object();

class DangoApi {
  DangoApi._();
  static final DangoApi I = DangoApi._();

  String? baseUrl;
  String? _lanToken;
  String? _profileToken;
  String? profileId;
  final Map<String, String> _providerCreds = {};
  final Map<String, ({String? referer, bool ua})> _mangaImageRules = {};

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = null;
    _lanToken = prefs.getString('lan_token');
    _profileToken = prefs.getString('profile_token');
    profileId = prefs.getString('profile_id');
    _providerCreds
      ..clear()
      ..addAll(_readProviderCreds(prefs));
  }

  Map<String, String> _readProviderCreds(SharedPreferences prefs) {
    final prefix = _prefKey('');
    final out = <String, String>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(prefix)) continue;
      final m = RegExp(r'^provider_(.+)_(cookie|ua)$')
          .firstMatch(key.substring(prefix.length));
      if (m == null) continue;
      final value = prefs.getString(key);
      if (value == null || value.isEmpty) continue;
      out['x-provider-${m[1]}-${m[2]}'] = value;
    }
    return out;
  }

  static const _devicePrefKeys = {
    'playerVideoDelayMs',
    'playerVideoDelayEnabled',
    'anime4kEnabled',
    'window_size',
  };

  String _prefKey(String key) {
    final id = profileId;
    if (id == null || id.isEmpty || id == 'default') return key;
    if (_devicePrefKeys.contains(key)) return key;
    return 'dango:profile:$id:$key';
  }

  Future<void> setPref(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey(key), value);
  }

  Future<String?> getPref(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_prefKey(key));
  }

  void setBaseUrl(String url) {
    baseUrl = url.replaceAll(RegExp(r'/+$'), '');
  }

  Map<String, String> get _headers {
    final cookies = [
      if (_lanToken != null) 'dango_lan_auth=$_lanToken',
      if (_profileToken != null) 'dango_profile=$_profileToken',
    ];
    return {
      if (cookies.isNotEmpty) 'Cookie': cookies.join('; '),
      'x-dango-profile-id': ?profileId,
      ..._providerCreds,
    };
  }

  Map<String, String> get authHeaders => _headers;

  Future<Map<String, String>> providerHeaders(String providerId) async {
    final prefs = await SharedPreferences.getInstance();
    final cookie = prefs.getString(_prefKey('provider_${providerId}_cookie'));
    final ua = prefs.getString(_prefKey('provider_${providerId}_ua'));
    return {
      if (cookie != null && cookie.isNotEmpty)
        'x-provider-$providerId-cookie': cookie,
      if (ua != null && ua.isNotEmpty) 'x-provider-$providerId-ua': ua,
    };
  }

  Future<void> setProviderAuth(
    String providerId, {
    String? cookie,
    String? ua,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final ck = _prefKey('provider_${providerId}_cookie');
    final uk = _prefKey('provider_${providerId}_ua');
    if (cookie == null || cookie.trim().isEmpty) {
      await prefs.remove(ck);
    } else {
      await prefs.setString(ck, cookie.trim());
    }
    if (ua == null || ua.trim().isEmpty) {
      await prefs.remove(uk);
    } else {
      await prefs.setString(uk, ua.trim());
    }
    _providerCreds.remove('x-provider-$providerId-cookie');
    _providerCreds.remove('x-provider-$providerId-ua');
    if (cookie != null && cookie.trim().isNotEmpty) {
      _providerCreds['x-provider-$providerId-cookie'] = cookie.trim();
    }
    if (ua != null && ua.trim().isNotEmpty) {
      _providerCreds['x-provider-$providerId-ua'] = ua.trim();
    }
  }

  Future<({String cookie, String ua})> getProviderAuth(
    String providerId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    return (
      cookie: prefs.getString(_prefKey('provider_${providerId}_cookie')) ?? '',
      ua: prefs.getString(_prefKey('provider_${providerId}_ua')) ?? '',
    );
  }

  String imageUrl(String? url) {
    if (url == null || url.isEmpty || url.startsWith('/api/')) {
      if (url != null && url.startsWith('/api/')) return '$baseUrl$url';
      return '';
    }
    return '$baseUrl/api/image-proxy?url=${Uri.encodeComponent(url)}';
  }

  String _absolutize(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) return url;
    return '$baseUrl$url';
  }

  bool _alreadyProxied(String url) =>
      url.startsWith('/api/') ||
      (baseUrl != null && url.startsWith('$baseUrl/api/'));

  String streamUrl(VideoLink link) {
    if (_alreadyProxied(link.link)) return _absolutize(link.link);
    final h = link.headers;
    final ref = h['Referer']?.toString();
    final origin = h['Origin']?.toString() ?? h['origin']?.toString();
    final ua = h['User-Agent']?.toString() ?? h['user-agent']?.toString();
    final cookie = h['Cookie']?.toString() ?? h['cookie']?.toString();
    var rawUrl = link.link;
    String? variant;
    final vMatch = RegExp(r'#v=(\d+)$').firstMatch(rawUrl);
    if (vMatch != null) {
      variant = vMatch.group(1);
      rawUrl = rawUrl.substring(0, vMatch.start);
    }
    var out = '$baseUrl/api/proxy?url=${Uri.encodeComponent(rawUrl)}';
    if (variant != null) out += '&variant=$variant';
    if (ref != null && ref.isNotEmpty) {
      out += '&referer=${Uri.encodeComponent(ref)}';
    }
    if (origin != null && origin.isNotEmpty) {
      out += '&origin=${Uri.encodeComponent(origin)}';
    }
    if (ua != null && ua.isNotEmpty) {
      out += '&ua=${Uri.encodeComponent(ua)}';
    }
    if (cookie != null && cookie.isNotEmpty) {
      out += '&cookie=${Uri.encodeComponent(cookie)}';
    }
    return out;
  }

  String tvStreamUrl(VideoLink link, String provider) {
    if (_alreadyProxied(link.link)) return _absolutize(link.link);
    final ref = link.headers['Referer']?.toString() ?? '';
    var out =
        '$baseUrl/api/tv/stream-proxy?url=${Uri.encodeComponent(link.link)}'
        '&referer=${Uri.encodeComponent(ref)}';
    if (provider.isNotEmpty) {
      out += '&provider=${Uri.encodeComponent(provider)}';
    }
    return out;
  }

  String subtitleUrl(
    String url, {
    String? referer,
    bool scrape = false,
    String? encoding,
  }) {
    if (_alreadyProxied(url)) return _absolutize(url);
    var out = '$baseUrl/api/subtitle-proxy?url=${Uri.encodeComponent(url)}';
    if (referer != null && referer.isNotEmpty) {
      out += '&referer=${Uri.encodeComponent(referer)}';
    }
    if (scrape) out += '&scrape=1';
    if (encoding != null && encoding.isNotEmpty) {
      out += '&enc=${Uri.encodeComponent(encoding)}';
    }
    return out;
  }

  Future<List<OpenSubLanguage>> tvOpenSubtitleLanguages(
    Map<String, dynamic> payload,
  ) async {
    final data = await query('tv.openSubtitleLanguages', payload);
    final list = data is Map ? data['languages'] : null;
    return list is List
        ? list.whereType<Map>().map(OpenSubLanguage.fromJson).toList()
        : const [];
  }

  Future<List<OpenSubFile>> tvOpenSubtitleFiles(
    Map<String, dynamic> payload,
  ) async {
    final data = await query('tv.openSubtitleFiles', payload);
    final list = data is Map ? data['files'] : null;
    return list is List
        ? list.whereType<Map>().map(OpenSubFile.fromJson).toList()
        : const [];
  }

  final _cache = <String, (dynamic, int)>{};
  static const _cacheTtl = 45000;
  static const _cacheable = {
    'data.seasonal',
    'data.latestReleases',
    'data.popularList',
    'data.thisWeek',
    'data.schedule',
    'data.spotlight',
    'data.genresAndTags',
    'providers.list',
    'tvHome.popular',
    'tvHome.trending',
    'tvHome.topRated',
    'tvHome.genres',
    'asmr.works',
    'asmr.popular',
    'asmr.latest',
    'asmr.tags',
    'radio.stations',
    'music.filters',
    'music.browse',
    'music.episodes',
    'music.streams',
  };

  Future<dynamic> query(
    String proc, [
    Map<String, dynamic>? input,
    Map<String, String>? extraHeaders,
  ]) async {
    final inputParam = input == null ? '{"0":{}}' : jsonEncode({'0': input});
    final key = '$proc|$inputParam';
    if (_cacheable.contains(proc)) {
      final hit = _cache[key];
      if (hit != null &&
          DateTime.now().millisecondsSinceEpoch - hit.$2 < _cacheTtl) {
        return hit.$1;
      }
    }
    final uri = Uri.parse(
      '$baseUrl/api/trpc/$proc?batch=1&input=${Uri.encodeComponent(inputParam)}',
    );
    final data = await _call(
      () => http.get(uri, headers: {..._headers, ...?extraHeaders}),
    );
    if (_cacheable.contains(proc)) {
      _cache[key] = (data, DateTime.now().millisecondsSinceEpoch);
    }
    return data;
  }

  Future<dynamic> mutate(
    String proc, [
    Map<String, dynamic>? input,
    Map<String, String>? extraHeaders,
  ]) async {
    _cache.clear();
    final uri = Uri.parse('$baseUrl/api/trpc/$proc?batch=1');
    return _call(
      () => http.post(
        uri,
        headers: {
          ..._headers,
          'Content-Type': 'application/json',
          ...?extraHeaders,
        },
        body: jsonEncode({'0': input ?? {}}),
      ),
    );
  }

  Future<dynamic> _call(Future<http.Response> Function() send) async {
    http.Response res;
    var attempt = 0;
    while (true) {
      res = await send().timeout(
        const Duration(seconds: 12),
        onTimeout: () => throw ApiException(0, 'Request timed out'),
      );
      final notReady = res.headers['x-dango-not-ready'] == '1';
      if (notReady && attempt < 5) {
        attempt++;
        await Future.delayed(Duration(milliseconds: 500 * attempt));
        continue;
      }
      break;
    }
    if (res.statusCode == 401) {
      final body = _tryJson(res.body);
      final error = (body is Map ? body['error'] : null)?.toString();
      if (error == 'LAN_AUTH_REQUIRED') {
        throw ApiException(401, error!, 'LAN_AUTH_REQUIRED');
      }
      throw ApiException(
        401,
        error ?? 'PROFILE_AUTH_REQUIRED',
        'PROFILE_AUTH_REQUIRED',
      );
    }
    final list = _tryJson(res.body);
    if (list is List && list.isNotEmpty && list[0] is Map) {
      final entry = list[0] as Map;
      if (entry['result'] != null) return entry['result']?['data'];
      final err = (entry['error'] as Map?) ?? const {};
      final data = (err['data'] as Map?) ?? const {};
      final cause = (data['cause'] as Map?) ?? const {};
      final code = (data['code'] ?? cause['code'])?.toString();
      final provider = cause['provider']?.toString();
      final message = (err['message'] ?? 'Unknown error').toString();
      throw ApiException(
        data['httpStatus'] as int? ?? res.statusCode,
        message,
        code,
        provider,
      );
    }
    if (res.statusCode >= 400) {
      final message =
          (list is Map ? list['error'] : null)?.toString() ??
          'HTTP ${res.statusCode}';
      throw ApiException(res.statusCode, message);
    }
    throw ApiException(res.statusCode, 'Unexpected server response');
  }

  dynamic _tryJson(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  Future<http.Response> _timed(Future<http.Response> req, [int seconds = 15]) =>
      req.timeout(Duration(seconds: seconds));

  Future<Map<dynamic, dynamic>> health() async {
    final res = await _timed(http.get(Uri.parse('$baseUrl/api/health')));
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'Server not ready');
    }
    return _tryJson(res.body) as Map? ?? {};
  }

  Future<Map<dynamic, dynamic>> appStatus() async {
    final res = await _timed(
      http.get(Uri.parse('$baseUrl/api/auth/app-status')),
    );
    return _tryJson(res.body) as Map? ?? {};
  }

  Future<void> appLogin(String password) async {
    final res = await _timed(
      http.post(
        Uri.parse('$baseUrl/api/auth/app-login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'password': password}),
      ),
    );
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'Invalid password');
    }
    _lanToken =
        _tokenFromSetCookie(res.headers['set-cookie'], 'dango_lan_auth') ??
        _lanToken;
    if (_lanToken == null) {
      throw ApiException(
        res.statusCode,
        'Login succeeded but the server returned no session token',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('lan_token', _lanToken!);
  }

  Future<void> appSetup(String password) async {
    final res = await _timed(
      http.post(
        Uri.parse('$baseUrl/api/auth/app-setup'),
        headers: {..._headers, 'Content-Type': 'application/json'},
        body: jsonEncode({'password': password}),
      ),
    );
    final body = _tryJson(res.body) as Map? ?? {};
    if (res.statusCode != 200) {
      throw ApiException(
        res.statusCode,
        (body['error'] ?? 'Failed to update password').toString(),
      );
    }
  }

  Future<void> appLogout() async {
    try {
      await _timed(
        http.post(Uri.parse('$baseUrl/api/auth/app-logout'), headers: _headers),
      );
    } catch (_) {
    } finally {
      _lanToken = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('lan_token');
    }
  }

  Future<void> clearLibraryDatabase() async {
    final res = await http.post(
      Uri.parse('$baseUrl/api/database/clear'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'confirm': true}),
    );
    final body = _tryJson(res.body) as Map? ?? {};
    if (res.statusCode != 200) {
      throw ApiException(
        res.statusCode,
        (body['error'] ?? 'Failed to clear database').toString(),
      );
    }
  }

  Future<void> refreshProviders() async {
    await http.post(
      Uri.parse('$baseUrl/api/providers/refresh'),
      headers: _headers,
    );
  }

  Future<Map<String, dynamic>> syncSettings() async {
    final data = await query('auth.syncSettings');
    return data is Map ? Map<String, dynamic>.from(data) : {};
  }

  Future<void> saveSyncProvider(String provider) async {
    await mutate('auth.saveSyncProvider', {'provider': provider});
  }

  Future<Map<String, dynamic>> githubStatus() async {
    final d = await query('auth.githubStatus');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<Map<String, dynamic>> githubStart() async {
    final d = await mutate('auth.githubStart');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<Map<String, dynamic>> githubPoll() async {
    final d = await query('auth.githubPoll');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<void> githubLogout() async {
    await mutate('auth.githubLogout');
  }

  Future<void> saveGithubAuth(String clientId) async {
    await mutate('auth.saveGithubAuth', {'clientId': clientId});
  }

  Future<Map<String, dynamic>> googleUser() async {
    final d = await query('auth.user');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<Map<String, dynamic>> googleConfigStatus() async {
    final d = await query('auth.configStatus');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<Map<String, dynamic>> googleAuthInfo() async {
    final d = await query('auth.googleAuth');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<Map<String, dynamic>> googleLogin() async {
    final d = await mutate('auth.googleLogin');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<void> googleLogout() async {
    await mutate('auth.logout');
  }

  Future<void> saveGoogleAuth({
    String? workerUrl,
    String? clientId,
    String? clientSecret,
  }) async {
    await mutate('auth.saveGoogleAuth', {
      'workerUrl': workerUrl ?? '',
      'clientId': clientId ?? '',
      'clientSecret': clientSecret ?? '',
    });
  }

  Future<Map<String, dynamic>> offlineDbInfo() async {
    final d = await query('settings.offlineDbInfo');
    return d is Map ? Map<String, dynamic>.from(d) : {};
  }

  Future<void> setOfflineDbAutoUpdate(bool enabled) async {
    await mutate('settings.setOfflineDbAutoUpdate', {'enabled': enabled});
  }

  Future<void> triggerOfflineDbUpdate() async {
    await mutate('settings.triggerOfflineDbUpdate');
  }

  Future<List<int>> backupDbBytes() async {
    final res = await _timed(
      http.get(Uri.parse('$baseUrl/api/backup-db'), headers: _headers),
      60,
    );
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'Backup failed');
    }
    return res.bodyBytes;
  }

  Future<Map<String, dynamic>> restoreDbBytes(
    List<int> bytes,
    String name,
  ) async {
    final req = http.MultipartRequest(
      'POST',
      Uri.parse('$baseUrl/api/restore-db'),
    );
    req.headers.addAll(_headers);
    req.files.add(
      http.MultipartFile.fromBytes('dbfile', bytes, filename: name),
    );
    final streamed = await req.send().timeout(const Duration(seconds: 120));
    final res = await http.Response.fromStream(streamed);
    final j = _tryJson(res.body) as Map? ?? {};
    if (res.statusCode != 200) {
      throw ApiException(
        res.statusCode,
        (j['error'] ?? 'Restore failed').toString(),
      );
    }
    return Map<String, dynamic>.from(j);
  }

  Future<Profile?> currentProfile() async {
    final res = await _timed(
      http.get(Uri.parse('$baseUrl/api/profiles/current'), headers: _headers),
    );
    if (res.statusCode != 200) return null;
    final body = _tryJson(res.body) as Map? ?? {};
    return body.isEmpty ? null : Profile.fromJson(body);
  }

  Future<String?> getSetting(String key) async {
    final data = await query('settings.getByKey', {'key': key});
    return data is Map ? data['value']?.toString() : null;
  }

  Future<void> setSetting(String key, String value) async {
    await mutate('settings.set', {'key': key, 'value': value});
  }

  Future<List<Profile>> profilesStatus() async {
    final res = await _timed(
      http.get(
        Uri.parse('$baseUrl/api/profiles/status'),
        headers: {if (_lanToken != null) 'Cookie': 'dango_lan_auth=$_lanToken'},
      ),
    );
    final body = _tryJson(res.body) as Map? ?? {};
    final list = (body['profiles'] as List?) ?? const [];
    return list.whereType<Map>().map(Profile.fromJson).toList();
  }

  Future<void> profileLogin(String id, String password) async {
    final res = await _timed(
      http.post(
        Uri.parse('$baseUrl/api/profiles/login'),
        headers: {
          'Content-Type': 'application/json',
          if (_lanToken != null) 'Cookie': 'dango_lan_auth=$_lanToken',
        },
        body: jsonEncode({'id': id, 'password': password}),
      ),
    );
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'Invalid profile password');
    }
    _profileToken = _tokenFromSetCookie(
      res.headers['set-cookie'],
      'dango_profile',
    );
    if (_profileToken == null) {
      throw ApiException(
        res.statusCode,
        'Login succeeded but the server returned no session token',
      );
    }
    profileId = id;
    final prefs = await SharedPreferences.getInstance();
    if (_profileToken != null) {
      await prefs.setString('profile_token', _profileToken!);
    }
    await prefs.setString('profile_id', id);
  }

  Future<void> profileLogout() async {
    try {
      await _timed(
        http.post(Uri.parse('$baseUrl/api/profiles/logout'), headers: _headers),
      );
    } catch (_) {
    } finally {
      _profileToken = null;
      profileId = null;
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('profile_token');
      await prefs.remove('profile_id');
    }
  }

  Future<void> profileUpdate({
    String? name,
    String? password,
    String? currentPassword,
    String? hint,
    Object? avatar = _noAvatar,
  }) async {
    final body = <String, dynamic>{};
    if (name != null) body['name'] = name;
    if (password != null) body['password'] = password;
    if (currentPassword != null) body['currentPassword'] = currentPassword;
    if (hint != null) body['hint'] = hint;
    if (avatar != _noAvatar) body['avatar'] = avatar;
    final res = await http.post(
      Uri.parse('$baseUrl/api/profiles/update'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    final j = _tryJson(res.body) as Map? ?? {};
    if (res.statusCode != 200) {
      throw ApiException(
        res.statusCode,
        (j['error'] ?? 'Update failed').toString(),
      );
    }
    final t = _tokenFromSetCookie(res.headers['set-cookie'], 'dango_profile');
    if (t != null) {
      _profileToken = t;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('profile_token', t);
    }
  }

  Future<void> profileCreate(
    String name,
    String password, [
    String hint = '',
  ]) async {
    final res = await http.post(
      Uri.parse('$baseUrl/api/profiles/create'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'name': name, 'password': password, 'hint': hint}),
    );
    final j = _tryJson(res.body) as Map? ?? {};
    if (res.statusCode != 200) {
      throw ApiException(
        res.statusCode,
        (j['error'] ?? 'Create failed').toString(),
      );
    }
  }

  Future<void> profileResetPassword(
    String id,
    String password, [
    String hint = '',
  ]) async {
    final res = await http.post(
      Uri.parse('$baseUrl/api/profiles/reset-password'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'id': id, 'password': password, 'hint': hint}),
    );
    final j = _tryJson(res.body) as Map? ?? {};
    if (res.statusCode != 200) {
      throw ApiException(
        res.statusCode,
        (j['error'] ?? 'Reset failed').toString(),
      );
    }
  }

  Future<void> profileDelete(String id) async {
    final res = await http.post(
      Uri.parse('$baseUrl/api/profiles/delete'),
      headers: {..._headers, 'Content-Type': 'application/json'},
      body: jsonEncode({'id': id, 'confirm': true}),
    );
    final j = _tryJson(res.body) as Map? ?? {};
    if (res.statusCode != 200) {
      throw ApiException(
        res.statusCode,
        (j['error'] ?? 'Delete failed').toString(),
      );
    }
  }

  String? _tokenFromSetCookie(String? setCookie, String name) {
    if (setCookie == null) return null;
    final match = RegExp('$name=([0-9a-f]{64})').firstMatch(setCookie);
    return match?.group(1);
  }

  Future<List<ProviderInfo>> providers({
    String kind = 'anime',
    bool includeMature = false,
    bool matureOnly = false,
  }) async {
    final res = await http.get(
      Uri.parse('$baseUrl/api/providers'),
      headers: _headers,
    );
    if (res.statusCode != 200) return const [];
    final body = _tryJson(res.body);
    final list = body is List
        ? body
        : body is Map
        ? ((body['value'] ?? body['data']) as List? ?? const [])
        : const [];
    for (final p in list.whereType<Map>()) {
      final pid = (p['id'] ?? '').toString().toLowerCase();
      if (pid.isEmpty) continue;
      final img = p['image'];
      _mangaImageRules[pid] = (
        referer: img is Map ? img['referer']?.toString() : null,
        ua: img is Map && img['ua'] == true,
      );
    }
    final kinds = <String>{kind, if (includeMature) 'hentai'};
    return list
        .whereType<Map>()
        .where((p) {
          if (p['loaded'] != true) return false;
          final k = (p['kind'] ?? 'anime').toString();
          final isMatureProvider = k == 'hentai' || p['mature'] == true;
          if (matureOnly) return k == 'hentai';
          if (kinds.contains(k)) return true;
          return includeMature && isMatureProvider;
        })
        .map(
          (p) => ProviderInfo(
            id: (p['id'] ?? '').toString(),
            label: (p['label'] ?? p['id'] ?? '').toString(),
            modes: ((p['modes'] as List?) ?? const [])
                .map((m) => m.toString())
                .toList(),
            servers: ((p['servers'] as List?) ?? const [])
                .map((s) => s.toString())
                .where((s) => s.isNotEmpty)
                .toList(),
            auth: ProviderAuth.fromJson(p['auth']),
          ),
        )
        .where((p) => p.id.isNotEmpty)
        .toList();
  }

  Future<ProviderInfo?> findProviderInfo(String id) async {
    final target = id.trim().toLowerCase();
    if (target.isEmpty) return null;
    try {
      final res = await http.get(
        Uri.parse('$baseUrl/api/providers'),
        headers: _headers,
      );
      if (res.statusCode != 200) return null;
      final body = _tryJson(res.body);
      final list = body is List
          ? body
          : body is Map
          ? ((body['value'] ?? body['data']) as List? ?? const [])
          : const [];
      for (final p in list.whereType<Map>()) {
        final pid = (p['id'] ?? '').toString();
        if (pid.toLowerCase() != target) continue;
        return ProviderInfo(
          id: pid,
          label: (p['label'] ?? pid).toString(),
          modes: ((p['modes'] as List?) ?? const [])
              .map((m) => m.toString())
              .toList(),
          servers: ((p['servers'] as List?) ?? const [])
              .map((s) => s.toString())
              .where((s) => s.isNotEmpty)
              .toList(),
          auth: ProviderAuth.fromJson(p['auth']),
        );
      }
    } catch (_) {}
    return null;
  }

  Future<List<Show>> popularList({
    String sort = 'TRENDING_DESC',
    int page = 1,
    int size = 20,
  }) async {
    final data = await query('data.popularList', {
      'sort': sort,
      'page': page,
      'size': size,
    });
    return _showList(data);
  }

  Future<List<Show>> spotlight({String source = 'trending'}) async =>
      _showList(await query('data.spotlight', {'source': source}));

  Future<List<Show>> latestReleases({
    String format = 'TV',
    int page = 1,
    int size = 20,
  }) async => _showList(
    await query('data.latestReleases', {
      'format': format,
      'page': page,
      'size': size,
    }),
  );

  Future<List<Show>> seasonal({
    String format = 'TV',
    int page = 1,
    int size = 14,
  }) async => _showList(
    await query('data.seasonal', {
      'format': format,
      'page': page,
      'size': size,
    }),
  );

  Future<List<Show>> thisWeek() async =>
      _showList(await query('continueWatching.thisWeek', {}));

  Future<List<Show>> schedule(String date, {String format = 'TV'}) async =>
      _showList(await query('data.schedule', {'date': date, 'format': format}));

  Future<List<Show>> search({
    String? q,
    int page = 1,
    int limit = 24,
    String? type,
    String? status,
    String? season,
    String? year,
    String? country,
    String? sortBy,
    String? genres,
    String? excludeGenres,
  }) async {
    final input = <String, dynamic>{
      'page': page,
      'limit': limit,
      'adult': 'false',
    };
    void put(String k, String? v) {
      if (v != null && v.isNotEmpty && v != 'ALL') input[k] = v;
    }

    put('query', q);
    put('type', type);
    put('status', status);
    put('season', season);
    put('year', year);
    put('country', country);
    put('sortBy', sortBy);
    put('genres', genres);
    put('excludeGenres', excludeGenres);
    return _showList(await query('data.search', input));
  }

  Future<List<Map<String, dynamic>>> matureCatalog() async {
    final res = await http.get(
      Uri.parse('$baseUrl/api/providers'),
      headers: _headers,
    );
    if (res.statusCode != 200) return const [];
    final body = _tryJson(res.body);
    final list = body is List
        ? body
        : body is Map
        ? ((body['value'] ?? body['data']) as List? ?? const [])
        : const [];
    return list
        .whereType<Map>()
        .where(
          (p) =>
              p['kind'] == 'hentai' ||
              p['kind'] == 'adult' ||
              p['mature'] == true,
        )
        .map((p) => Map<String, dynamic>.from(p))
        .toList();
  }

  Future<Map<String, dynamic>> matureFilters() async {
    final d = await query('data.matureFilters');
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<Map<String, dynamic>> matureSearch(Map<String, dynamic> input) async {
    final d = await query('data.matureSearch', input);
    return d is Map
        ? Map<String, dynamic>.from(d)
        : const {'data': <dynamic>[]};
  }

  Future<Map<String, dynamic>> matureResolve(String title) async {
    final d = await query('data.matureResolve', {'title': title});
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<Map<String, dynamic>> matureAllocate(
    Map<String, dynamic> input,
  ) async {
    final d = await mutate('data.matureAllocate', input);
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<List<VideoSource>> matureStream(
    String provider,
    String nativeId, {
    String episode = '1',
  }) async {
    final data = await query('data.matureStream', {
      'provider': provider,
      'nativeId': nativeId,
      'episode': episode,
    });
    return data is List
        ? data.whereType<Map>().map(VideoSource.fromJson).toList()
        : const [];
  }

  Future<Map<String, dynamic>> genresAndTags() async {
    final d = await query('data.genresAndTags');
    return d is Map
        ? d.cast<String, dynamic>()
        : <String, dynamic>{'genres': <String>[], 'tags': <String>[]};
  }

  Future<List<Show>> tvTrending({
    String mediaType = 'all',
    String timeWindow = 'week',
    int page = 1,
  }) async {
    final data = await query('tv.trending', {
      'mediaType': mediaType,
      'timeWindow': timeWindow,
      'page': page,
    });
    return _showList(data);
  }

  Future<List<Show>> tvSearch({
    String q = '',
    int page = 1,
    String type = 'multi',
    String genre = '',
    String year = '',
    String sortBy = 'popularity.desc',
  }) async {
    final data = await query('tv.search', {
      'q': q,
      'page': page,
      'type': type,
      'genre': genre,
      'year': year,
      'sortBy': sortBy,
    });
    return _showList(data);
  }

  Future<Map<String, dynamic>?> tvDetails(String type, String id) async {
    final data = await query('tv.details', {'type': type, 'id': id});
    return data is Map ? Map<String, dynamic>.from(data) : null;
  }

  Future<Map<String, dynamic>> tvEpisodes(String id, int season) async {
    final data = await query('tv.episodes', {'id': id, 'season': '$season'});
    return data is Map
        ? Map<String, dynamic>.from(data)
        : const {'episodes': []};
  }

  Future<Map<String, dynamic>> tvSources({
    required String provider,
    required String type,
    required String tmdbId,
    int? season,
    int? episode,
    String? title,
    String? year,
    String? imdbId,
    String? totalSeasons,
    String? server,
  }) async {
    final data = await query('tv.sources', {
      'provider': provider,
      'type': type,
      'tmdbId': tmdbId,
      'season': ?season,
      'episode': ?episode,
      'title': ?title,
      'year': ?year,
      'imdbId': ?imdbId,
      'totalSeasons': ?totalSeasons,
      'server': ?server,
    });
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }

  Future<Show?> showMeta(String id) async {
    final data = await query('data.showMeta', {'id': id});
    return data is Map && data.isNotEmpty ? Show.fromJson(data) : null;
  }

  Future<List<String>> episodes(
    String showId, {
    String mode = 'sub',
    String? provider,
  }) async {
    final input = {'showId': showId, 'mode': mode, 'provider': ?provider};
    final extra = provider == null ? null : await providerHeaders(provider);
    final data = await query('data.episodes', input, extra);
    if (data is Map) {
      return ((data['episodes'] as List?) ?? const [])
          .map((e) => e.toString())
          .toList();
    }
    return const [];
  }

  Future<Map<String, ({String? title, String? thumbnail})>> episodeMeta(
    String showId, {
    int start = 1,
    int end = 100,
  }) async {
    final data = await query('data.episodeMeta', {
      'showId': showId,
      'start': start,
      'end': end,
    });
    if (data is! Map) return const {};
    final out = <String, ({String? title, String? thumbnail})>{};
    for (final entry in data.entries) {
      final value = entry.value;
      if (value is! Map) continue;
      final title = value['title']?.toString().trim();
      final thumbnail = value['thumbnail']?.toString().trim();
      out[entry.key.toString()] = (
        title: title == null || title.isEmpty ? null : title,
        thumbnail: thumbnail == null || thumbnail.isEmpty ? null : thumbnail,
      );
    }
    return out;
  }

  Future<List<VideoSource>> video(
    String showId,
    String episodeNumber, {
    String mode = 'sub',
    String? provider,
  }) async {
    final extra = provider == null ? null : await providerHeaders(provider);
    final data = await query('data.video', {
      'showId': showId,
      'episodeNumber': episodeNumber,
      'mode': mode,
      'provider': ?provider,
    }, extra);
    return data is List
        ? data.whereType<Map>().map(VideoSource.fromJson).toList()
        : const [];
  }

  Future<List<SkipInterval>> skipTimes(
    String showId,
    String episodeNumber,
  ) async {
    try {
      final data = await query('data.skipTimes', {
        'showId': showId,
        'episodeNumber': episodeNumber,
      });
      if (data is Map && data['found'] == true && data['results'] is List) {
        return (data['results'] as List)
            .whereType<Map>()
            .map(SkipInterval.tryFrom)
            .whereType<SkipInterval>()
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  Future<List<ContinueItem>> continueWatching({
    int page = 1,
    int limit = 14,
  }) async {
    final data = await query('watchlist.continueWatchingAll', {
      'page': page,
      'limit': limit,
    });
    if (data is Map && data['data'] is List) {
      return (data['data'] as List)
          .whereType<Map>()
          .map(ContinueItem.fromJson)
          .toList();
    }
    return const [];
  }

  Future<List<ContinueItem>> tvContinueWatching({int limit = 24}) async {
    final data = await query('tvProgress.continueWatching', {'limit': limit});
    final rows = data is Map && data['data'] is List
        ? data['data'] as List
        : data is List
        ? data
        : const [];
    return rows
        .whereType<Map>()
        .map((j) {
          final mediaType = (j['mediaType'] ?? j['type'] ?? 'tv').toString();
          final tmdbId = (j['tmdbId'] ?? j['id'] ?? '').toString();
          final season = (j['season'] as num?)?.toInt();
          final episode = (j['episode'] as num?)?.toInt();
          return ContinueItem.fromJson({
            'id': tmdbId,
            'type': mediaType,
            'name': j['title'] ?? j['name'],
            'thumbnail': j['poster'] ?? j['image'],
            'bannerImage': j['backdrop'],
            'year': j['year'],
            'description': j['overview'],
            'isAdult': j['adult'] == 1 || j['adult'] == true,
            'episodeNumber': season != null && episode != null
                ? 'S${season}E$episode'
                : '${episode ?? j['episodeNumber'] ?? 1}',
            'currentTime': j['currentTime'] ?? 0,
            'duration': j['duration'] ?? 0,
          });
        })
        .where((c) => !c.show.isAdult)
        .toList();
  }

  List<AppNotification> _parseNotifications(
    dynamic data,
    AppNotification Function(Map<dynamic, dynamic>) parse,
  ) {
    if (data is! List) return const [];
    return data.whereType<Map>().map(parse).toList();
  }

  Future<List<AppNotification>> notifications() async => _parseNotifications(
    await query('notifications.list'),
    AppNotification.animeRelease,
  );

  Future<List<AppNotification>> infoNotifications() async =>
      _parseNotifications(
        await query('notifications.info'),
        AppNotification.animeInfo,
      );

  Future<void> dismissNotification(String showId, String episodeNumber) =>
      mutate('notifications.dismiss', {
        'showId': showId,
        'episodeNumber': episodeNumber,
      });

  Future<void> dismissInfoNotification(String showId, String episodeNumber) =>
      mutate('notifications.dismissInfo', {
        'showId': showId,
        'episodeNumber': episodeNumber,
      });

  Future<void> clearAllNotifications() => mutate('notifications.clearAll');

  Future<void> clearAllInfoNotifications() => mutate('notifications.clearInfo');

  Future<List<AppNotification>> tvNotifications() async => _parseNotifications(
    await query('tvNotifications.list'),
    AppNotification.tvRelease,
  );

  Future<List<AppNotification>> tvInfoNotifications() async =>
      _parseNotifications(
        await query('tvNotifications.info'),
        AppNotification.tvInfo,
      );

  Future<void> dismissTvNotification(String mediaId, int season, int episode) =>
      mutate('tvNotifications.dismiss', {
        'mediaId': mediaId,
        'season': season,
        'episode': episode,
      });

  Future<void> dismissTvInfoNotification(
    String mediaId,
    int season,
    int episode,
  ) => mutate('tvNotifications.dismissInfo', {
    'mediaId': mediaId,
    'season': season,
    'episode': episode,
  });

  Future<void> clearAllTvNotifications() => mutate('tvNotifications.clearAll');

  Future<void> clearAllTvInfoNotifications() =>
      mutate('tvNotifications.clearInfo');

  Future<Map<dynamic, dynamic>> discoveryStatus() async {
    final data = await query('discovery.status');
    return data is Map ? data : <dynamic, dynamic>{};
  }

  Future<void> triggerDiscovery() => mutate('discovery.refresh');

  Future<List<SystemNotification>> systemNotifications() async {
    final data = await query('data.systemNotifications');
    if (data is! List) return const [];
    return data.whereType<Map>().map(SystemNotification.fromJson).toList();
  }

  Future<List<WatchlistItem>> watchlist({
    String? status,
    int page = 1,
    int limit = 30,
    String? query,
    String? type,
    String? season,
    String? year,
    String? genres,
    String? excludeGenres,
    String? sortBy,
  }) async {
    final input = <String, dynamic>{'page': page, 'limit': limit};
    void put(String k, String? v) {
      if (v != null && v.isNotEmpty && v != 'ALL') input[k] = v;
    }

    put('status', status);
    put('query', query);
    put('type', type);
    put('season', season);
    put('year', year);
    put('genres', genres);
    put('excludeGenres', excludeGenres);
    put('sortBy', sortBy);
    final data = await this.query('watchlist.list', input);
    final list = data is Map ? data['data'] : null;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((m) => WatchlistItem.fromJson(m))
        .where((w) => !w.show.isAdult)
        .toList();
  }

  Future<List<WatchlistItem>> continueWatchingAll({
    int page = 1,
    int limit = 30,
    String? query,
    String? type,
    String? season,
    String? year,
    String? genres,
    String? excludeGenres,
    String? sortBy,
  }) async {
    final input = <String, dynamic>{'page': page, 'limit': limit};
    void put(String k, String? v) {
      if (v != null && v.isNotEmpty && v != 'ALL') input[k] = v;
    }

    put('query', query);
    put('type', type);
    put('season', season);
    put('year', year);
    put('genres', genres);
    put('excludeGenres', excludeGenres);
    put('sortBy', sortBy);
    final data = await this.query('watchlist.continueWatchingAll', input);
    final list = data is Map ? data['data'] : null;
    if (list is! List) return const [];
    return list
        .whereType<Map>()
        .map((j) {
          final m = Map<dynamic, dynamic>.from(j);
          m['_libraryId'] = (m['_libraryId'] ?? m['id'] ?? '').toString();
          return WatchlistItem.fromJson(m);
        })
        .where((w) => !w.show.isAdult)
        .toList();
  }

  Future<Map<dynamic, dynamic>> watchlistCheck(String showId) async {
    final data = await query('watchlist.check', {'showId': showId});
    return data is Map ? data : {'inWatchlist': false, 'status': null};
  }

  Future<void> watchlistAdd(Show show) => mutate('watchlist.add', {
    'id': show.id,
    'name': show.name,
    'thumbnail': show.thumbnail,
    'englishName': show.englishName,
    'nativeName': show.nativeName,
    'type': show.type,
    'isAdult': show.isAdult,
  });

  Future<void> watchlistRemove(String id) =>
      mutate('watchlist.remove', {'id': id});

  Future<void> watchlistSetStatus(String id, String status) =>
      mutate('watchlist.setStatus', {'id': id, 'status': status});

  Future<void> watchlistBatchStatus(List<String> ids, String status) =>
      mutate('watchlist.batchStatus', {'ids': ids, 'status': status});

  Future<void> watchlistRemoveMany(List<String> ids) =>
      mutate('watchlist.removeMany', {'ids': ids});

  Future<void> continueWatchingRemoveMany(List<String> ids) =>
      mutate('continueWatching.removeMany', {'ids': ids});

  Future<int> continueWatchingAdultCount({String contentType = 'anime'}) async {
    final d = await query('continueWatching.adultCount', {
      'contentType': contentType,
    });
    return d is Map ? ((d['count'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<int> continueWatchingPurgeAdult({String contentType = 'anime'}) async {
    final d = await mutate('continueWatching.purgeAdult', {
      'contentType': contentType,
    });
    return d is Map ? ((d['removed'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<int> tvProgressAdultCount() async {
    final d = await query('tvProgress.adultCount', {});
    return d is Map ? ((d['count'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<int> tvProgressPurgeAdult() async {
    final d = await mutate('tvProgress.purgeAdult', {});
    return d is Map ? ((d['removed'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<int> asmrProgressAdultCount() async {
    final d = await query('asmrProgress.adultCount', {});
    return d is Map ? ((d['count'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<int> asmrProgressPurgeAdult() async {
    final d = await mutate('asmrProgress.purgeAdult', {});
    return d is Map ? ((d['removed'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<List<WatchlistItem>> tvWatchlist({
    String? status,
    int page = 1,
    int limit = 30,
  }) async {
    final input = <String, dynamic>{'page': page, 'limit': limit};
    if (status != null && status.isNotEmpty) input['status'] = status;
    final data = await query('tvLibrary.list', input);
    if (data is Map && data['data'] is List) {
      return (data['data'] as List)
          .whereType<Map>()
          .map((j) {
            final m = Map<dynamic, dynamic>.from(j);
            final libId = (m['id'] ?? '').toString();
            m['_libraryId'] = libId;
            m['id'] = (m['tmdbId'] ?? m['id'] ?? '').toString();
            m['type'] = (m['mediaType'] ?? m['type'] ?? 'tv').toString();
            m['name'] = m['title'] ?? m['name'];
            m['thumbnail'] = m['poster'] ?? m['thumbnail'];
            m['bannerImage'] = m['backdrop'] ?? m['bannerImage'];
            return WatchlistItem.fromJson(m);
          })
          .where((w) => !w.show.isAdult)
          .toList();
    }
    return const [];
  }

  Future<void> tvWatchlistRemove(String id) =>
      mutate('tvLibrary.remove', {'id': id});

  Future<void> tvWatchlistSetStatus(String id, String status) =>
      mutate('tvLibrary.setStatus', {'id': id, 'status': status});

  Future<void> tvWatchlistBatchStatus(List<String> ids, String status) =>
      mutate('tvLibrary.batchStatus', {'ids': ids, 'status': status});

  Future<void> tvWatchlistRemoveMany(List<String> ids) =>
      mutate('tvLibrary.removeMany', {'ids': ids});

  Future<void> tvProgressRemoveMany(List<String> ids) =>
      mutate('tvProgress.removeMany', {'ids': ids});

  Future<Map<dynamic, dynamic>> tvWatchlistCheck(
    String type,
    String tmdbId,
  ) async {
    final data = await query('tvLibrary.check', {
      'id': tvMediaId(type, tmdbId),
    });
    return data is Map ? data : {'inLibrary': false, 'status': null};
  }

  Future<Map<String, dynamic>> insightsSummary() async {
    final d = await query('insights.summary');
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<List<Map<String, dynamic>>> insightsGenreCards() async {
    final d = await query('insights.genreCards');
    return d is List
        ? d.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
        : const [];
  }

  Future<List<Map<String, dynamic>>> insightsRecommendations({
    bool refresh = false,
  }) async {
    final d = await query(
      'insights.recommendations',
      refresh ? {'refresh': true} : null,
    );
    final list = d is Map ? d['candidates'] : d;
    return list is List
        ? list
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const [];
  }

  Future<Map<String, dynamic>> insightsDayEpisodes(String day) async {
    final d = await query('insights.dayEpisodes', {'day': day});
    return d is Map
        ? Map<String, dynamic>.from(d)
        : {'day': day, 'shows': const []};
  }

  Future<List<Map<String, dynamic>>> insightsCleanup() async {
    final d = await query('insights.cleanup');
    final list = d is Map ? d['items'] : d;
    return list is List
        ? list
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const [];
  }

  Future<Map<String, dynamic>> insightsRecap({
    required int year,
    String? season,
  }) async {
    final d = await query('insights.recap', {
      'year': year,
      if (season != null && season.isNotEmpty) 'season': season,
    });
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<void> dismissRecap({required int year, String? season}) => mutate(
    'insights.dismissRecap',
    {'year': year, if (season != null && season.isNotEmpty) 'season': season},
  );

  Future<void> discordHeartbeat(String sessionId, {bool bye = false}) =>
      mutate('discord.heartbeat', {'sessionId': sessionId, 'bye': bye});

  Future<void> discordClearPresence(String sessionId) =>
      mutate('discord.clear', {'sessionId': sessionId});

  Future<void> discordPageStatus({
    required String page,
    required String sessionId,
  }) => mutate('discord.pageStatus', {'page': page, 'sessionId': sessionId});

  Future<Map<String, dynamic>?> discordPresenceState() async {
    final d = await query('discord.presenceState');
    return d is Map ? Map<String, dynamic>.from(d) : null;
  }

  Future<void> discordAsmrPresence({
    required String title,
    required String trackLabel,
    required bool isPlaying,
    required String thumbnail,
    List<String> thumbnails = const [],
    required num currentTime,
    required num duration,
    required bool isAdult,
    required String rjCode,
    required String sessionId,
  }) => mutate('discord.asmrPresence', {
    'title': title,
    'trackLabel': trackLabel,
    'isPlaying': isPlaying,
    'thumbnail': thumbnail,
    'thumbnails': thumbnails,
    'currentTime': currentTime,
    'duration': duration,
    'isAdult': isAdult,
    'rjCode': rjCode,
    'sessionId': sessionId,
  });

  Future<void> discordMangaPresence({
    required String title,
    required String chapterLabel,
    required bool isPlaying,
    required String thumbnail,
    List<String> thumbnails = const [],
    required bool isAdult,
    required String sessionId,
  }) => mutate('discord.mangaPresence', {
    'title': title,
    'chapterLabel': chapterLabel,
    'isPlaying': isPlaying,
    'thumbnail': thumbnail,
    'thumbnails': thumbnails,
    'isAdult': isAdult,
    'sessionId': sessionId,
  });

  Future<void> discordAnimePresence({
    required String title,
    required String episodeLabel,
    required bool isPlaying,
    required String thumbnail,
    required num currentTime,
    required num duration,
    required bool isAdult,
    required String sessionId,
  }) => mutate('discord.animePresence', {
    'title': title,
    'episodeLabel': episodeLabel,
    'isPlaying': isPlaying,
    'thumbnail': thumbnail,
    'currentTime': currentTime,
    'duration': duration,
    'isAdult': isAdult,
    'sessionId': sessionId,
  });

  Future<void> discordTvPresence({
    required String title,
    required String episodeLabel,
    required bool isPlaying,
    required String thumbnail,
    required num currentTime,
    required num duration,
    required bool isAdult,
    required String sessionId,
  }) => mutate('discord.tvPresence', {
    'title': title,
    'episodeLabel': episodeLabel,
    'isPlaying': isPlaying,
    'thumbnail': thumbnail,
    'currentTime': currentTime,
    'duration': duration,
    'isAdult': isAdult,
    'sessionId': sessionId,
  });

  Future<void> _discordMediaPresence(
    String kind, {
    required String title,
    required String trackLabel,
    required bool isPlaying,
    required String thumbnail,
    required num currentTime,
    num duration = 0,
    required String sessionId,
  }) => mutate('discord.$kind', {
    'title': title,
    'trackLabel': trackLabel,
    'isPlaying': isPlaying,
    'thumbnail': thumbnail,
    'currentTime': currentTime,
    'duration': duration,
    'sessionId': sessionId,
  });

  Future<void> discordMusicPresence({
    required String title,
    required String trackLabel,
    required bool isPlaying,
    required String thumbnail,
    required num currentTime,
    num duration = 0,
    required String sessionId,
  }) => _discordMediaPresence(
    'musicPresence',
    title: title,
    trackLabel: trackLabel,
    isPlaying: isPlaying,
    thumbnail: thumbnail,
    currentTime: currentTime,
    duration: duration,
    sessionId: sessionId,
  );

  Future<void> discordRadioPresence({
    required String title,
    required String trackLabel,
    required bool isPlaying,
    required String thumbnail,
    required num currentTime,
    required String sessionId,
  }) => _discordMediaPresence(
    'radioPresence',
    title: title,
    trackLabel: trackLabel,
    isPlaying: isPlaying,
    thumbnail: thumbnail,
    currentTime: currentTime,
    sessionId: sessionId,
  );

  Future<List<Map<String, dynamic>>> providerRegistries() async {
    final data = await query('settings.providerRegistries');
    final rows = data is Map && data['registries'] is List
        ? data['registries'] as List
        : const [];
    return rows
        .whereType<Map>()
        .map((r) => Map<String, dynamic>.from(r))
        .toList();
  }

  Future<void> setProviderRegistries(
    List<Map<String, dynamic>> registries,
  ) async {
    await mutate('settings.setProviderRegistries', {'registries': registries});
  }

  Future<String> resolveMatureRegistry() async {
    final d = await mutate('settings.resolveMatureRegistry');
    return d is Map ? (d['url'] ?? '').toString() : '';
  }

  // Trackers
  Future<Map<String, dynamic>> trackerStatus() async {
    final d = await query('tracker.status');
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<Map<String, dynamic>> trackerAnilistAuth(String token) async {
    final d = await mutate('tracker.anilistAuth', {'token': token.trim()});
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<void> trackerAnilistDisconnect() =>
      mutate('tracker.anilistDisconnect');

  Future<Map<String, dynamic>> trackerSync({
    String provider = 'anilist',
  }) async {
    final d = await mutate('tracker.sync', {'provider': provider});
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<Map<String, dynamic>> trackerAnilistConfig() async {
    final d = await query('tracker.anilistConfig');
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<Map<String, dynamic>> trackerMalConfig() async {
    final d = await query('tracker.malConfig');
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<void> trackerMalSaveConfig({
    required String clientId,
    String? clientSecret,
  }) => mutate('tracker.malSaveConfig', {
    'clientId': clientId.trim(),
    if (clientSecret != null && clientSecret.trim().isNotEmpty)
      'clientSecret': clientSecret.trim(),
  });

  Future<Map<String, dynamic>> trackerMalLogin(String redirectUri) async {
    final d = await mutate('tracker.malLogin', {'redirectUri': redirectUri});
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<void> trackerMalDisconnect() => mutate('tracker.malDisconnect');

  Future<Map<String, dynamic>> trackerMangaSync({
    String direction = 'two-way',
  }) async {
    final d = await mutate('tracker.mangaSync', {'direction': direction});
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<Map<String, dynamic>> trackerMangaMalSync() async {
    final d = await mutate('tracker.mangaMalSync');
    return d is Map ? Map<String, dynamic>.from(d) : const {};
  }

  Future<void> tvWatchlistAdd({
    required String type,
    required String tmdbId,
    required String title,
    String? poster,
    String? backdrop,
    String? year,
    String? overview,
  }) => mutate('tvLibrary.add', {
    'tmdbId': int.tryParse(tmdbId),
    'mediaType': type.toLowerCase() == 'movie' ? 'movie' : 'tv',
    'title': title,
    'poster': ?poster,
    'backdrop': ?backdrop,
    'year': ?year,
    'overview': ?overview,
    'status': 'Watching',
  });

  String tvMediaId(String type, String tmdbId) =>
      '${type.toLowerCase() == 'movie' ? 'movie' : 'tv'}:$tmdbId';

  Future<({num time, num duration, int? season, int? episode})>
  tvProgressLatest(
    String type,
    String tmdbId, {
    int? season,
    int? episode,
  }) async {
    final data = await query('tvProgress.latest', {
      'mediaId': tvMediaId(type, tmdbId),
      'season': ?season,
      'episode': ?episode,
    });
    if (data is! Map) {
      return (time: 0, duration: 0, season: null, episode: null);
    }
    var v = (data['currentTime'] as num?) ?? 0;
    var d = (data['duration'] as num?) ?? 0;
    if (v > 86400) v = v / 1000;
    if (d > 86400) d = d / 1000;
    return (
      time: v,
      duration: d,
      season: (data['season'] as num?)?.toInt(),
      episode: (data['episode'] as num?)?.toInt(),
    );
  }

  Future<void> tvSaveProgress({
    required String type,
    required String tmdbId,
    required int season,
    required int episode,
    required num currentTime,
    required num duration,
    String? title,
    String? poster,
    String? backdrop,
    String? year,
  }) => mutate('tvProgress.save', {
    'mediaId': tvMediaId(type, tmdbId),
    'season': season,
    'episode': episode,
    'currentTime': currentTime,
    'duration': duration,
    'title': ?title,
    'poster': ?poster,
    'backdrop': ?backdrop,
    'year': ?year,
    'tmdbId': int.tryParse(tmdbId),
    'mediaType': type.toLowerCase() == 'movie' ? 'movie' : 'tv',
  });

  Future<({List<AsmrWork> shows, bool hasNext, String provider})> asmrBrowse({
    String q = '',
    int page = 1,
    String sort = '',
    String rating = '',
    String provider = '',
    bool allowAdult = false,
  }) async {
    final data = await query('asmr.browse', {
      'q': ?(q.trim().isEmpty ? null : q.trim()),
      'page': page,
      'sort': ?(sort.isEmpty ? null : sort),
      'rating': ?(rating.isEmpty ? null : rating),
      'provider': ?(provider.isEmpty ? null : provider),
    });
    if (data is! Map) {
      return (shows: const <AsmrWork>[], hasNext: false, provider: provider);
    }
    final p = (data['provider'] ?? provider).toString();
    final shows = ((data['shows'] as List?) ?? const [])
        .whereType<Map>()
        .map((j) => AsmrWork.fromJson(j, provider: p))
        .where((w) => allowAdult || !w.isAdult)
        .toList();
    return (shows: shows, hasNext: data['hasNext'] == true, provider: p);
  }

  Future<AsmrWorkDetail?> asmrWork(String rj, {String provider = ''}) async {
    final data = await query('asmr.work', {
      'rj': rj,
      'provider': ?(provider.isEmpty ? null : provider),
    });
    return data is Map ? AsmrWorkDetail.fromJson(data) : null;
  }

  Future<Map<String, dynamic>> asmrFilters({String provider = ''}) async {
    final data = await query('asmr.filters', {
      'provider': ?(provider.isEmpty ? null : provider),
    });
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }

  Future<List<AsmrContinueItem>> asmrContinueListening({
    int limit = 24,
    bool allowAdult = false,
  }) async {
    final data = await query('asmrProgress.continueListening', {
      'limit': limit,
    });
    final rows = data is Map ? data['data'] : data;
    return rows is List
        ? rows
              .whereType<Map>()
              .map(AsmrContinueItem.fromJson)
              .where((i) => allowAdult || !i.isAdult)
              .toList()
        : const [];
  }

  Future<List<AsmrContinueItem>> asmrLibrary({
    String status = 'All',
    int page = 1,
    int limit = 24,
    bool allowAdult = false,
  }) async {
    final data = await query('asmrLibrary.list', {
      'status': status,
      'page': page,
      'limit': limit,
    });
    final rows = data is Map ? data['data'] : data;
    return rows is List
        ? rows
              .whereType<Map>()
              .map(AsmrContinueItem.fromJson)
              .where((i) => allowAdult || !i.isAdult)
              .toList()
        : const [];
  }

  Future<Map<dynamic, dynamic>> asmrLibraryCheck(String id) async {
    final data = await query('asmrLibrary.check', {'id': id});
    return data is Map ? data : {'inLibrary': false, 'status': null};
  }

  Future<void> asmrLibraryAdd({
    required String rjCode,
    required String title,
    String? thumbnail,
    String status = 'Listening',
    bool isAdult = false,
  }) => mutate('asmrLibrary.add', {
    'rjCode': rjCode,
    'title': title,
    'thumbnail': ?thumbnail,
    'status': status,
    'isAdult': isAdult,
  });

  Future<void> asmrLibraryRemove(String id) =>
      mutate('asmrLibrary.remove', {'id': id});
  Future<void> asmrLibrarySetStatus(String id, String status) =>
      mutate('asmrLibrary.setStatus', {'id': id, 'status': status});
  Future<void> asmrLibraryBatchStatus(List<String> ids, String status) =>
      mutate('asmrLibrary.batchStatus', {'ids': ids, 'status': status});
  Future<void> asmrLibraryRemoveMany(List<String> ids) =>
      mutate('asmrLibrary.removeMany', {'ids': ids});

  Future<void> asmrSaveProgress({
    required String workId,
    required int trackIndex,
    required String trackLabel,
    required num currentTime,
    required num duration,
    String? title,
    String? thumbnail,
    String? rjCode,
    bool isAdult = false,
  }) => mutate('asmrProgress.save', {
    'workId': workId,
    'trackIndex': trackIndex,
    'trackLabel': trackLabel,
    'currentTime': currentTime,
    'duration': duration,
    'title': ?title,
    'thumbnail': ?thumbnail,
    'rjCode': ?rjCode,
    'isAdult': isAdult ? 1 : 0,
  });

  Future<List<Map<String, dynamic>>> asmrProgressByWork(String workId) async {
    final data = await query('asmrProgress.getByWork', {'workId': workId});
    final rows = data is Map ? data['progress'] : data;
    return rows is List
        ? rows
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList()
        : const [];
  }

  Future<void> asmrProgressRemoveMany(List<String> ids) =>
      mutate('asmrProgress.removeMany', {'ids': ids});

  Future<List<RadioStation>> radioStations() async {
    final data = await query('radio.stations', {});
    final rows = data is Map ? data['stations'] : data;
    return rows is List
        ? rows.whereType<Map>().map(RadioStation.fromJson).toList()
        : const [];
  }

  Future<List<RadioStation>> radioSearch(String q) async {
    if (q.trim().isEmpty) return const [];
    final data = await query('radio.search', {'q': q.trim()});
    final rows = data is Map ? data['stations'] : data;
    return rows is List
        ? rows.whereType<Map>().map(RadioStation.fromJson).toList()
        : const [];
  }

  Future<MusicFilters> musicFilters({String provider = ''}) async {
    final data = await query('music.filters', {
      'provider': ?(provider.isEmpty ? null : provider),
    });
    return data is Map ? MusicFilters.fromJson(data) : const MusicFilters();
  }

  Future<MusicBrowseResult> musicBrowse({
    String q = '',
    int page = 1,
    String entity = '',
    String firstLetter = '',
    String season = '',
    int? year,
    String format = '',
    String type = '',
    String sort = '',
    bool shuffle = false,
    bool currentSeason = false,
    int? yearFrom,
    int? yearTo,
    String provider = '',
  }) async {
    final data = await query('music.browse', {
      'q': ?(q.trim().isEmpty ? null : q.trim()),
      'page': page,
      'entity': ?(entity.isEmpty ? null : entity),
      'firstLetter': ?(firstLetter.isEmpty ? null : firstLetter),
      'season': ?(season.isEmpty ? null : season),
      'year': ?year,
      'format': ?(format.isEmpty ? null : format),
      'type': ?(type.isEmpty ? null : type),
      'sort': ?(sort.isEmpty ? null : sort),
      if (shuffle) 'shuffle': true,
      if (currentSeason) 'currentSeason': true,
      'yearFrom': ?yearFrom,
      'yearTo': ?yearTo,
      'provider': ?(provider.isEmpty ? null : provider),
    });
    if (data is! Map) return const MusicBrowseResult();
    final p = (data['provider'] ?? provider).toString();
    return MusicBrowseResult(
      shows: ((data['shows'] as List?) ?? const [])
          .whereType<Map>()
          .map(MusicShow.fromJson)
          .toList(),
      hasNext: data['hasNext'] == true,
      provider: p,
    );
  }

  Future<MusicEpisodes> musicEpisodes(
    String showId, {
    String provider = '',
  }) async {
    final data = await query('music.episodes', {
      'showId': showId,
      'provider': ?(provider.isEmpty ? null : provider),
    });
    return data is Map
        ? MusicEpisodes.fromJson(data)
        : MusicEpisodes(showId: showId);
  }

  Future<MusicStreams> musicStreams(
    String showId,
    String episode, {
    String provider = '',
  }) async {
    final data = await query('music.streams', {
      'showId': showId,
      'episode': episode,
      'provider': ?(provider.isEmpty ? null : provider),
    });
    return data is Map
        ? MusicStreams.fromJson(data)
        : MusicStreams(showId: showId, episode: episode);
  }

  String mangaPageSrc(String provider, String url) {
    if (url.isEmpty) return url;
    final referer = _mangaImageRules[provider.toLowerCase()]?.referer;
    if (referer == null || referer.isEmpty) return url;
    return '/api/proxy?url=${Uri.encodeComponent(url)}'
        '&referer=${Uri.encodeComponent(referer)}';
  }

  String mangaCoverSrc(String provider, String url) {
    if (url.isEmpty) return url;
    final rule = _mangaImageRules[provider.toLowerCase()];
    if (rule?.ua == true) {
      return '/api/image-proxy?url=${Uri.encodeComponent(url)}'
          '&ua=${Uri.encodeComponent('Dango/3.0 (+https://github.com/serifpersia/dango)')}';
    }
    final referer = rule?.referer;
    if (referer != null && referer.isNotEmpty) {
      return mangaPageSrc(provider, url);
    }
    return url;
  }

  String _mangaResolvedCover(String provider, Map<dynamic, dynamic> j) =>
      mangaCoverSrc(provider, (j['cover'] ?? '').toString());

  Future<List<MangaSummary>> mangaTrending({String provider = ''}) async {
    final data = await query('manga.trending', {
      'provider': ?(provider.isEmpty ? null : provider),
    });
    final rows = data is List
        ? data
        : (data is Map && data['data'] is List
              ? data['data'] as List
              : const []);
    return rows.whereType<Map>().map((j) {
      final p = (j['provider'] ?? provider).toString();
      return MangaSummary.fromJson(
        j,
        provider: p,
        resolvedCover: _mangaResolvedCover(p, j),
      );
    }).toList();
  }

  Future<({List<MangaSummary> items, bool hasNext, String provider})>
  mangaSearch({
    String provider = '',
    String q = '',
    int page = 1,
    int limit = 24,
    String sort = '',
    String status = '',
    String type = '',
    String rating = 'safe',
    bool mature = false,
  }) async {
    final data = await query('manga.search', {
      'provider': ?(provider.isEmpty ? null : provider),
      'q': ?(q.trim().isEmpty ? null : q.trim()),
      'page': page,
      'limit': limit,
      'sort': ?(sort.isEmpty ? null : sort),
      'status': ?(status.isEmpty ? null : status),
      'type': ?(type.isEmpty ? null : type),
      'rating': rating.isEmpty ? null : rating,
      'mature': mature ? '1' : null,
    });
    if (data is! Map) {
      return (
        items: const <MangaSummary>[],
        hasNext: false,
        provider: provider,
      );
    }
    final p = (data['provider'] ?? provider).toString();
    final items = ((data['items'] as List?) ?? const [])
        .whereType<Map>()
        .map(
          (j) => MangaSummary.fromJson(
            j,
            provider: p,
            resolvedCover: _mangaResolvedCover(p, j),
          ),
        )
        .toList();
    return (items: items, hasNext: data['hasNext'] == true, provider: p);
  }

  Future<MangaDetail?> mangaInfo(
    String provider,
    String id, {
    String rating = 'safe',
    bool mature = false,
  }) async {
    final data = await query('manga.info', {
      'provider': provider,
      'id': id,
      'rating': rating,
      'mature': mature ? '1' : null,
    });
    if (data is! Map || data.containsKey('error')) return null;
    return MangaDetail.fromJson(
      data,
      provider: provider,
      resolvedCover: _mangaResolvedCover(provider, data),
    );
  }

  Future<List<String>> mangaPages(String provider, String chapterId) async {
    final data = await query('manga.pages', {
      'provider': provider,
      'id': chapterId,
    });
    final rows = data is Map ? data['pages'] : data;
    return rows is List ? rows.map((e) => e.toString()).toList() : const [];
  }

  Future<Map<String, dynamic>> mangaFilters({String provider = ''}) async {
    final data = await query('manga.filters', {
      'provider': ?(provider.isEmpty ? null : provider),
    });
    return data is Map ? Map<String, dynamic>.from(data) : const {};
  }

  Future<List<MangaLibraryItem>> mangaLibrary({
    String status = 'All',
    int page = 1,
    int limit = 30,
  }) async {
    final data = await query('mangaLibrary.list', {
      'status': status,
      'page': page,
      'limit': limit,
    });
    final rows = data is Map ? data['data'] : data;
    return rows is List
        ? rows.whereType<Map>().map((j) {
            final p = (j['provider'] ?? '').toString();
            return MangaLibraryItem.fromJson(
              j,
              resolvedCover: _mangaResolvedCover(p, j),
            );
          }).toList()
        : const [];
  }

  Future<Map<dynamic, dynamic>> mangaLibraryCheck(String id) async {
    final data = await query('mangaLibrary.check', {'id': id});
    return data is Map ? data : {'inLibrary': false, 'status': null};
  }

  Future<void> mangaLibraryAdd({
    required String provider,
    required String mangaId,
    required String title,
    String cover = '',
    String status = 'Reading',
    String? author,
    String? altTitle,
    String? contentRating,
  }) => mutate('mangaLibrary.add', {
    'provider': provider,
    'mangaId': mangaId,
    'title': title,
    'cover': cover,
    'status': status,
    'author': ?author,
    'altTitle': ?altTitle,
    'contentRating': ?contentRating,
  });

  Future<void> mangaLibraryRemove(String id) =>
      mutate('mangaLibrary.remove', {'id': id});
  Future<void> mangaLibrarySetStatus(String id, String status) =>
      mutate('mangaLibrary.setStatus', {'id': id, 'status': status});
  Future<void> mangaLibraryBatchStatus(List<String> ids, String status) =>
      mutate('mangaLibrary.batchStatus', {'ids': ids, 'status': status});
  Future<void> mangaLibraryRemoveMany(List<String> ids) =>
      mutate('mangaLibrary.removeMany', {'ids': ids});

  Future<List<MangaProgressRow>> mangaProgressByManga(String libraryId) async {
    final data = await query('mangaProgress.byManga', {'mangaId': libraryId});
    final rows = data is Map ? (data['progress'] ?? data['data']) : data;
    return rows is List
        ? rows.whereType<Map>().map(MangaProgressRow.fromJson).toList()
        : const [];
  }

  Future<void> mangaSaveProgress({
    required String libraryId,
    required String chapterId,
    required String chapterNumber,
    required int page,
    required int pageCount,
    String? title,
    String? cover,
    String? provider,
    String? altTitle,
    String? contentRating,
  }) => mutate('mangaProgress.save', {
    'mangaId': libraryId,
    'chapterId': chapterId,
    'chapterNumber': chapterNumber,
    'page': page,
    'pageCount': pageCount,
    'title': ?title,
    'cover': ?cover,
    'provider': ?provider,
    'altTitle': ?altTitle,
    'contentRating': ?contentRating,
  });

  Future<List<MangaContinueItem>> mangaContinueReading({int limit = 24}) async {
    final data = await query('mangaProgress.continueReading', {'limit': limit});
    final rows = data is Map ? data['data'] : data;
    return rows is List
        ? rows.whereType<Map>().map((j) {
            final p = (j['provider'] ?? '').toString();
            return MangaContinueItem.fromJson(
              j,
              resolvedCover: _mangaResolvedCover(p, j),
            );
          }).toList()
        : const [];
  }

  Future<void> mangaProgressRemove(String libraryId) =>
      mutate('mangaProgress.remove', {'mangaId': libraryId});

  Future<void> mangaProgressRemoveMany(List<String> ids) =>
      mutate('mangaProgress.removeMany', {'ids': ids});

  Future<int> mangaProgressAdultCount() async {
    final d = await query('mangaProgress.adultCount', {});
    return d is Map ? ((d['count'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<int> mangaProgressPurgeAdult() async {
    final d = await mutate('mangaProgress.purgeAdult', {});
    return d is Map ? ((d['removed'] as num?)?.toInt() ?? 0) : 0;
  }

  Future<List<String>> watchedEpisodes(String showId) async {
    final data = await query('progress.getWatchedEpisodes', {'showId': showId});
    return data is List ? data.map((e) => e.toString()).toList() : const [];
  }

  Future<({num time, num duration})> resumeData(
    String showId,
    String episodeNumber,
  ) async {
    final data = await query('progress.getEpisode', {
      'showId': showId,
      'episodeNumber': episodeNumber,
    });
    if (data is! Map) return (time: 0, duration: 0);
    var v = (data['currentTime'] as num?) ?? 0;
    var d = (data['duration'] as num?) ?? 0;
    if (v > 86400) v = v / 1000;
    if (d > 86400) d = d / 1000;
    return (time: v, duration: d);
  }

  Future<void> saveProgress(
    Show show,
    String episodeNumber,
    num currentTime,
    num duration, {
    bool isPlaying = true,
  }) async {
    await mutate('progress.updateProgress', {
      'showId': show.id,
      'episodeNumber': episodeNumber,
      'currentTime': currentTime,
      'duration': duration,
      'showName': show.name,
      'showThumbnail': show.thumbnail,
      'englishName': show.englishName,
      'nativeName': show.nativeName,
      'type': show.type,
      'isAdult': show.isAdult,
      'isPlaying': isPlaying,
    });
  }

  Future<({String episodeNumber, num resumeTime})?> queueSuggested(
    String showId,
  ) async {
    final data = await query('watchlist.queueSuggested', {'showId': showId});
    if (data is! Map) return null;
    final ep = data['episodeNumber']?.toString();
    if (ep == null || ep.isEmpty) return null;
    return (episodeNumber: ep, resumeTime: (data['resumeTime'] as num?) ?? 0);
  }

  List<Show> _showList(dynamic data) {
    final list = data is Map ? data['results'] : data;
    return list is List
        ? list
              .whereType<Map>()
              .map(Show.fromJson)
              .where((s) => !s.isAdult)
              .toList()
        : const [];
  }
}
