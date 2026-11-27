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

  bool get isLanAuth =>
      code == 'LAN_AUTH_REQUIRED' || message == 'LAN_AUTH_REQUIRED';
  bool get isProfileAuth =>
      code == 'PROFILE_AUTH_REQUIRED' || message == 'PROFILE_AUTH_REQUIRED';
  bool get isProviderAuth => code == 'AUTH_REQUIRED';
}

class DangoApi {
  DangoApi._();
  static final DangoApi I = DangoApi._();

  String? baseUrl;
  String? _lanToken;
  String? _profileToken;
  String? profileId;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    baseUrl = null;
    _lanToken = prefs.getString('lan_token');
    _profileToken = prefs.getString('profile_token');
    profileId = prefs.getString('profile_id');
  }

  Future<void> setPref(String key, String value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(key, value);
  }

  Future<String?> getPref(String key) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(key);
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
    };
  }

  Map<String, String> get authHeaders => _headers;

  Future<Map<String, String>> providerHeaders(String providerId) async {
    final prefs = await SharedPreferences.getInstance();
    final cookie = prefs.getString('provider_${providerId}_cookie');
    final ua = prefs.getString('provider_${providerId}_ua');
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
    final ck = 'provider_${providerId}_cookie';
    final uk = 'provider_${providerId}_ua';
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
  }

  Future<({String cookie, String ua})> getProviderAuth(
    String providerId,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    return (
      cookie: prefs.getString('provider_${providerId}_cookie') ?? '',
      ua: prefs.getString('provider_${providerId}_ua') ?? '',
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

  String subtitleUrl(String url, {String? referer}) {
    if (_alreadyProxied(url)) return _absolutize(url);
    var out = '$baseUrl/api/subtitle-proxy?url=${Uri.encodeComponent(url)}';
    if (referer != null && referer.isNotEmpty) {
      out += '&referer=${Uri.encodeComponent(referer)}';
    }
    return out;
  }

  Future<dynamic> query(
    String proc, [
    Map<String, dynamic>? input,
    Map<String, String>? extraHeaders,
  ]) async {
    final inputParam = input == null ? '{"0":{}}' : jsonEncode({'0': input});
    final uri = Uri.parse(
      '$baseUrl/api/trpc/$proc?batch=1&input=${Uri.encodeComponent(inputParam)}',
    );
    return _call(() => http.get(uri, headers: {..._headers, ...?extraHeaders}));
  }

  Future<dynamic> mutate(
    String proc, [
    Map<String, dynamic>? input,
    Map<String, String>? extraHeaders,
  ]) async {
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
      res = await send();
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
    if (res.statusCode >= 400) {
      final body = _tryJson(res.body);
      throw ApiException(
        res.statusCode,
        (body is Map ? body['error'] : null)?.toString() ??
            'HTTP ${res.statusCode}',
      );
    }
    final list = _tryJson(res.body);
    if (list is! List || list.isEmpty) {
      throw ApiException(res.statusCode, 'Unexpected server response');
    }
    final entry = list[0] as Map;
    if (entry['result'] != null) return entry['result']?['data'];
    final err = (entry['error'] as Map?) ?? const {};
    final data = (err['data'] as Map?) ?? const {};
    final cause = (data['cause'] as Map?) ?? const {};
    throw ApiException(
      data['httpStatus'] as int? ?? res.statusCode,
      (err['message'] ?? 'Unknown error').toString(),
      (data['code'] ?? cause['code'])?.toString(),
      cause['provider']?.toString(),
    );
  }

  dynamic _tryJson(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }

  // ---- auth / boot ----

  Future<Map<dynamic, dynamic>> health() async {
    final res = await http.get(Uri.parse('$baseUrl/api/health'));
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'Server not ready');
    }
    return _tryJson(res.body) as Map? ?? {};
  }

  Future<Map<dynamic, dynamic>> appStatus() async {
    final res = await http.get(Uri.parse('$baseUrl/api/auth/app-status'));
    return _tryJson(res.body) as Map? ?? {};
  }

  Future<void> appLogin(String password) async {
    final res = await http.post(
      Uri.parse('$baseUrl/api/auth/app-login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'password': password}),
    );
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'Invalid password');
    }
    _lanToken =
        _tokenFromSetCookie(res.headers['set-cookie'], 'dango_lan_auth') ??
        _lanToken;
    final prefs = await SharedPreferences.getInstance();
    if (_lanToken != null) await prefs.setString('lan_token', _lanToken!);
  }

  Future<Profile?> currentProfile() async {
    final res = await http.get(
      Uri.parse('$baseUrl/api/profiles/current'),
      headers: _headers,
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
    final res = await http.get(
      Uri.parse('$baseUrl/api/profiles/status'),
      headers: {if (_lanToken != null) 'Cookie': 'dango_lan_auth=$_lanToken'},
    );
    final body = _tryJson(res.body) as Map? ?? {};
    final list = (body['profiles'] as List?) ?? const [];
    return list.whereType<Map>().map(Profile.fromJson).toList();
  }

  Future<void> profileLogin(String id, String password) async {
    final res = await http.post(
      Uri.parse('$baseUrl/api/profiles/login'),
      headers: {
        'Content-Type': 'application/json',
        if (_lanToken != null) 'Cookie': 'dango_lan_auth=$_lanToken',
      },
      body: jsonEncode({'id': id, 'password': password}),
    );
    if (res.statusCode != 200) {
      throw ApiException(res.statusCode, 'Invalid profile password');
    }
    _profileToken = _tokenFromSetCookie(
      res.headers['set-cookie'],
      'dango_profile',
    );
    profileId = id;
    final prefs = await SharedPreferences.getInstance();
    if (_profileToken != null) {
      await prefs.setString('profile_token', _profileToken!);
    }
    await prefs.setString('profile_id', id);
  }

  String? _tokenFromSetCookie(String? setCookie, String name) {
    if (setCookie == null) return null;
    final match = RegExp('$name=([0-9a-f]{64})').firstMatch(setCookie);
    return match?.group(1);
  }

  // ---- anime ----

  Future<List<ProviderInfo>> providers({String kind = 'anime'}) async {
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
        .where((p) => p['loaded'] == true && p['kind'] == kind)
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
    String? type,
    String? sortBy,
  }) async {
    final input = <String, dynamic>{
      'page': page,
      'limit': 24,
      'adult': 'false',
    };
    if (q != null && q.isNotEmpty) input['query'] = q;
    if (type != null && type.isNotEmpty) input['type'] = type;
    if (sortBy != null && sortBy.isNotEmpty) input['sortBy'] = sortBy;
    return _showList(await query('data.search', input));
  }

  // ---- tv ----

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

  Future<List<SubTrack>> tvSubtitles({
    required String type,
    required String tmdbId,
    int? season,
    int? episode,
  }) async {
    final data = await query('tv.subtitles', {
      'type': type,
      'tmdbId': tmdbId,
      'season': season?.toString(),
      'episode': episode?.toString(),
    });
    if (data is Map && data['subtitles'] is List) {
      return (data['subtitles'] as List)
          .whereType<Map>()
          .map(SubTrack.fromJson)
          .toList();
    }
    return const [];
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
          .where((c) => !c.show.isAdult)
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

  // ---- watchlist ----

  Future<List<WatchlistItem>> watchlist({
    String? status,
    int page = 1,
    int limit = 30,
  }) async {
    final input = <String, dynamic>{'page': page, 'limit': limit};
    if (status != null && status.isNotEmpty) input['status'] = status;
    final data = await query('watchlist.list', input);
    if (data is Map && data['data'] is List) {
      return (data['data'] as List)
          .whereType<Map>()
          .map(WatchlistItem.fromJson)
          .where((w) => !w.show.isAdult)
          .toList();
    }
    return const [];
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

  Future<Map<dynamic, dynamic>> tvWatchlistCheck(
    String type,
    String tmdbId,
  ) async {
    final data = await query('tvLibrary.check', {
      'id': tvMediaId(type, tmdbId),
    });
    return data is Map ? data : {'inLibrary': false, 'status': null};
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

  // ---- progress ----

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
