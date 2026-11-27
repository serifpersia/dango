class Show {
  final String id;
  final String name;
  final String? englishName;
  final String? nativeName;
  final String? thumbnail;
  final String? bannerImage;
  final String? type;
  final String? status;
  final String? description;
  final int? year;
  final bool isAdult;
  final num? score;
  final dynamic episodeCount;
  final int? episodeNumber;
  final List<String> genres;

  Show({
    required this.id,
    required this.name,
    this.englishName,
    this.nativeName,
    this.thumbnail,
    this.bannerImage,
    this.type,
    this.status,
    this.description,
    this.year,
    this.isAdult = false,
    this.score,
    this.episodeCount,
    this.episodeNumber,
    this.genres = const [],
  });

  String get displayTitle => englishName?.isNotEmpty == true
      ? englishName!
      : (name.isNotEmpty ? name : (nativeName ?? ''));

  static Show fromJson(Map<dynamic, dynamic> j) => Show(
    id: (j['_id'] ?? j['id'] ?? '').toString(),
    name: (j['name'] ?? j['title'] ?? '').toString(),
    englishName: (j['englishName'] as String?)?.trim().isEmpty == true
        ? null
        : j['englishName'] as String?,
    nativeName: j['nativeName'] as String?,
    thumbnail: (j['thumbnail'] ?? j['image'] ?? j['poster']) as String?,
    bannerImage: (j['bannerImage'] ?? j['backdrop']) as String?,
    type: j['type'] as String?,
    status: j['status'] as String?,
    description: (j['description'] ?? j['overview']) as String?,
    year: j['year'] is int
        ? j['year'] as int
        : int.tryParse('${j['year']}'.split('-').first),
    isAdult: j['isAdult'] == true || j['isAdult'] == 1 || j['adult'] == true,
    score: j['score'] is num
        ? j['score'] as num
        : (j['vote_average'] is num ? j['vote_average'] as num : null),
    episodeCount: j['episodeCount'] ?? j['number_of_episodes'],
    episodeNumber: j['episodeNumber'] is num
        ? (j['episodeNumber'] as num).toInt()
        : int.tryParse('${j['episodeNumber']}'),
    genres: ((j['genres'] as List?) ?? const [])
        .map((g) => g is Map ? (g['name'] ?? '').toString() : g.toString())
        .where((g) => g.isNotEmpty)
        .toList(),
  );
}

class ContinueItem {
  final Show show;
  final String episodeNumber;
  final num currentTime;
  final num duration;

  ContinueItem(this.show, this.episodeNumber, this.currentTime, this.duration);

  static ContinueItem fromJson(Map<dynamic, dynamic> j) => ContinueItem(
    Show.fromJson(j),
    (j['episodeNumber'] ?? '1').toString(),
    (j['currentTime'] as num?) ?? 0,
    (j['duration'] as num?) ?? 0,
  );
}

class WatchlistItem {
  final String id;
  final Show show;
  final String status;

  WatchlistItem(this.show, this.status, {String? id}) : id = id ?? show.id;

  static WatchlistItem fromJson(Map<dynamic, dynamic> j) => WatchlistItem(
    Show.fromJson(j),
    (j['status'] ?? '').toString(),
    id: (j['_libraryId'] ?? j['id'] ?? '').toString(),
  );
}

class VideoLink {
  final String resolutionStr;
  final String link;
  final bool hls;
  final Map<dynamic, dynamic> headers;

  VideoLink(this.resolutionStr, this.link, this.hls, this.headers);

  static VideoLink fromJson(Map<dynamic, dynamic> j) => VideoLink(
    (j['resolutionStr'] ?? '').toString(),
    (j['link'] ?? '').toString(),
    j['hls'] == true,
    (j['headers'] as Map?) ?? const {},
  );
}

class SubTrack {
  final String language;
  final String label;
  final String url;

  SubTrack(this.language, this.label, this.url);

  static SubTrack fromJson(Map<dynamic, dynamic> j) => SubTrack(
    (j['language'] ?? '').toString(),
    (j['label'] ?? '').toString(),
    (j['url'] ?? j['src'] ?? '').toString(),
  );
}

class VideoSource {
  final String sourceName;
  final bool isIframe;
  final List<VideoLink> links;
  final List<SubTrack> subtitles;

  VideoSource(this.sourceName, this.isIframe, this.links, this.subtitles);

  static VideoSource fromJson(Map<dynamic, dynamic> j) => VideoSource(
    (j['sourceName'] ?? 'Source').toString(),
    j['type'] == 'iframe',
    ((j['links'] as List?) ?? const [])
        .whereType<Map>()
        .map(VideoLink.fromJson)
        .toList(),
    ((j['subtitles'] as List?) ?? const [])
        .whereType<Map>()
        .map(SubTrack.fromJson)
        .toList(),
  );
}

class SkipInterval {
  final String skipType;
  final num startTime;
  final num endTime;

  SkipInterval(this.skipType, this.startTime, this.endTime);

  static SkipInterval? tryFrom(Map<dynamic, dynamic> r) {
    final interval = r['interval'];
    if (interval is! Map) return null;
    return SkipInterval(
      (r['skipType'] ?? r['skip_type'] ?? '').toString(),
      (interval['startTime'] as num?) ?? 0,
      (interval['endTime'] as num?) ?? 0,
    );
  }
}

class ProviderAuth {
  final String type;
  final String label;
  final String siteUrl;
  final String cookieName;
  final bool needsUa;
  final String instructions;

  const ProviderAuth({
    this.type = 'none',
    this.label = '',
    this.siteUrl = '',
    this.cookieName = '',
    this.needsUa = false,
    this.instructions = '',
  });

  bool get isCookie => type == 'cookie' || type == 'browser_verify';

  static ProviderAuth fromJson(dynamic j) {
    if (j is! Map) return const ProviderAuth();
    return ProviderAuth(
      type: (j['type'] ?? 'none').toString(),
      label: (j['label'] ?? '').toString(),
      siteUrl: (j['siteUrl'] ?? '').toString(),
      cookieName: (j['cookieName'] ?? '').toString(),
      needsUa: j['needsUa'] == true,
      instructions: (j['instructions'] ?? '').toString(),
    );
  }
}

class ProviderInfo {
  final String id;
  final String label;
  final List<String> modes;
  final List<String> servers;
  final ProviderAuth auth;

  ProviderInfo({
    required this.id,
    required this.label,
    this.modes = const [],
    this.servers = const [],
    this.auth = const ProviderAuth(),
  });

  bool supports(String mode) => modes.isEmpty || modes.contains(mode);
  bool get needsAuth => auth.isCookie;
}

class Profile {
  final String id;
  final String name;
  final bool owner;
  final bool protected;
  final String? image;

  Profile(this.id, this.name, this.owner, this.protected, {this.image});

  static Profile fromJson(Map<dynamic, dynamic> j) => Profile(
    (j['id'] ?? '').toString(),
    (j['name'] ?? '').toString(),
    j['owner'] == true,
    j['protected'] == true,
    image: (j['image'] ?? j['cloudAvatar'] ?? j['avatar'])?.toString(),
  );
}
