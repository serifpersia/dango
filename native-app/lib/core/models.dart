enum TitlePreference { name, nativeName, englishName }

class TitlePrefs {
  static TitlePreference current = TitlePreference.englishName;

  static TitlePreference parse(String? value) => switch (value) {
    'name' => TitlePreference.name,
    'nativeName' => TitlePreference.nativeName,
    'englishName' => TitlePreference.englishName,
    _ => TitlePreference.englishName,
  };

  static String display(String name, String? native, String? english) {
    String fallback(String? v) => v?.isNotEmpty == true ? v! : name;
    return switch (current) {
      TitlePreference.name =>
        name.isNotEmpty ? name : (native ?? english ?? ''),
      TitlePreference.nativeName => fallback(native),
      TitlePreference.englishName => fallback(english),
    };
  }
}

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

  String get displayTitle => TitlePrefs.display(name, nativeName, englishName);

  Show copyWith({
    String? id,
    String? name,
    String? englishName,
    String? nativeName,
    String? thumbnail,
    String? bannerImage,
    String? type,
    String? status,
    String? description,
    int? year,
    bool? isAdult,
    num? score,
    dynamic episodeCount,
    int? episodeNumber,
    List<String>? genres,
  }) => Show(
    id: id ?? this.id,
    name: name ?? this.name,
    englishName: englishName ?? this.englishName,
    nativeName: nativeName ?? this.nativeName,
    thumbnail: thumbnail ?? this.thumbnail,
    bannerImage: bannerImage ?? this.bannerImage,
    type: type ?? this.type,
    status: status ?? this.status,
    description: description ?? this.description,
    year: year ?? this.year,
    isAdult: isAdult ?? this.isAdult,
    score: score ?? this.score,
    episodeCount: episodeCount ?? this.episodeCount,
    episodeNumber: episodeNumber ?? this.episodeNumber,
    genres: genres ?? this.genres,
  );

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

class AsmrWork {
  final String id;
  final String name;
  final String? thumbnail;
  final String? description;
  final bool isAdult;
  final String? rating;
  final String? provider;

  const AsmrWork({
    required this.id,
    required this.name,
    this.thumbnail,
    this.description,
    this.isAdult = false,
    this.rating,
    this.provider,
  });

  String get rjCode => id.trim().toUpperCase();

  static AsmrWork fromJson(Map<dynamic, dynamic> j, {String? provider}) {
    final rating = (j['rating'] as String?)?.trim();
    final isAdult =
        j['isAdult'] == true ||
        j['isAdult'] == 1 ||
        rating?.toLowerCase() == 'nsfw';
    return AsmrWork(
      id: (j['id'] ?? j['_id'] ?? '').toString().trim().toUpperCase(),
      name: (j['name'] ?? j['title'] ?? '').toString(),
      thumbnail: j['thumbnail'] as String?,
      description: j['description'] as String?,
      isAdult: isAdult,
      rating: rating,
      provider: provider,
    );
  }
}

class AsmrTrack {
  final String resolutionStr;
  final String link;
  final bool hls;

  const AsmrTrack(this.resolutionStr, this.link, this.hls);

  static AsmrTrack fromJson(Map<dynamic, dynamic> j) => AsmrTrack(
    (j['resolutionStr'] ?? j['title'] ?? 'Track').toString(),
    (j['link'] ?? j['url'] ?? '').toString(),
    j['hls'] == true,
  );
}

class AsmrChapter {
  final num time;
  final String label;

  const AsmrChapter(this.time, this.label);

  static AsmrChapter fromJson(Map<dynamic, dynamic> j) => AsmrChapter(
    (j['time'] as num?) ?? 0,
    (j['label'] ?? j['title'] ?? '').toString(),
  );
}

class AsmrWorkDetail {
  final String rjCode;
  final String description;
  final List<AsmrTrack> tracks;
  final List<String> images;
  final List<AsmrChapter> chapters;
  final String? provider;

  const AsmrWorkDetail({
    required this.rjCode,
    required this.description,
    required this.tracks,
    required this.images,
    required this.chapters,
    this.provider,
  });

  static AsmrWorkDetail fromJson(Map<dynamic, dynamic> j) => AsmrWorkDetail(
    rjCode: (j['rjCode'] ?? '').toString().toUpperCase(),
    description: (j['description'] ?? '').toString(),
    tracks: ((j['tracks'] as List?) ?? const [])
        .whereType<Map>()
        .map(AsmrTrack.fromJson)
        .toList(),
    images: ((j['images'] as List?) ?? const [])
        .map((e) => e.toString())
        .toList(),
    chapters: ((j['chapters'] as List?) ?? const [])
        .whereType<Map>()
        .map(AsmrChapter.fromJson)
        .toList(),
    provider: j['provider']?.toString(),
  );
}

class AsmrContinueItem {
  final String id;
  final String rjCode;
  final String title;
  final String? thumbnail;
  final bool isAdult;
  final int trackIndex;
  final String? trackLabel;
  final num currentTime;
  final num duration;
  final num? progressAt;

  const AsmrContinueItem({
    required this.id,
    required this.rjCode,
    required this.title,
    this.thumbnail,
    this.isAdult = false,
    this.trackIndex = 0,
    this.trackLabel,
    this.currentTime = 0,
    this.duration = 0,
    this.progressAt,
  });

  String get progressLabel {
    final ct = currentTime.toDouble();
    final dur = duration.toDouble();
    String fmt(int s) {
      final h = s ~/ 3600;
      final m = (s % 3600) ~/ 60;
      final sec = (s % 60).toString().padLeft(2, '0');
      return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
    }

    if (ct > 5 && dur > 5 && ct < dur * 0.8) {
      return '${fmt(ct.toInt())} / ${fmt(dur.toInt())}';
    }
    if (ct > 0 && (dur <= 5 || ct >= dur * 0.8)) return 'Watched';
    if (trackLabel != null && trackLabel!.isNotEmpty) return trackLabel!;
    return 'Not started';
  }

  static AsmrContinueItem fromJson(Map<dynamic, dynamic> j) => AsmrContinueItem(
    id: (j['id'] ?? j['workId'] ?? j['rjCode'] ?? '').toString(),
    rjCode: (j['rjCode'] ?? j['id'] ?? '').toString().toUpperCase(),
    title: (j['title'] ?? j['name'] ?? '').toString(),
    thumbnail: j['thumbnail'] as String?,
    isAdult: j['isAdult'] == true || j['isAdult'] == 1,
    trackIndex: (j['trackIndex'] as num?)?.toInt() ?? 0,
    trackLabel: j['trackLabel'] as String?,
    currentTime: (j['currentTime'] as num?) ?? 0,
    duration: (j['duration'] as num?) ?? 0,
    progressAt: j['progressAt'] as num?,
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

const mangaStatuses = ['Reading', 'Completed', 'On-Hold', 'Dropped', 'Planned'];

String mangaLibraryId(String provider, String mangaId) =>
    '${provider.toLowerCase()}:$mangaId';

({String provider, String id})? parseMangaKey(String key) {
  final i = key.indexOf(':');
  if (i <= 0 || i == key.length - 1) return null;
  return (provider: key.substring(0, i), id: key.substring(i + 1));
}

class MangaSummary {
  final String id;
  final String provider;
  final String title;
  final String? altTitle;
  final String cover;
  final String rawCover;
  final String? status;
  final int? year;
  final String? type;
  final List<String> genres;
  final String? contentRating;
  final String? latestChapter;
  final String? description;

  const MangaSummary({
    required this.id,
    required this.provider,
    required this.title,
    this.altTitle,
    this.cover = '',
    this.rawCover = '',
    this.status,
    this.year,
    this.type,
    this.genres = const [],
    this.contentRating,
    this.latestChapter,
    this.description,
  });

  String get libraryId => mangaLibraryId(provider, id);

  Show toShow() => Show(
    id: libraryId,
    name: title,
    thumbnail: cover.isEmpty ? null : cover,
    bannerImage: cover.isEmpty ? null : cover,
    type: 'manga',
    status: status,
    description: description,
    year: year,
    genres: genres,
  );

  static MangaSummary fromJson(
    Map<dynamic, dynamic> j, {
    String provider = '',
    String? resolvedCover,
  }) {
    final raw = (j['cover'] ?? j['thumbnail'] ?? '').toString();
    final yr = j['year'];
    return MangaSummary(
      id: (j['id'] ?? j['mangaId'] ?? '').toString(),
      provider: (j['provider'] ?? provider).toString().toLowerCase(),
      title: (j['title'] ?? j['name'] ?? '').toString(),
      altTitle: (j['altTitle'] as String?)?.isEmpty == true
          ? null
          : j['altTitle'] as String?,
      cover: resolvedCover ?? raw,
      rawCover: raw,
      status: j['status'] as String?,
      year: yr is num ? yr.toInt() : int.tryParse('$yr'),
      type: j['type'] as String?,
      genres: ((j['genres'] as List?) ?? (j['tags'] as List?) ?? const [])
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toList(),
      contentRating: j['contentRating'] as String?,
      latestChapter: (j['latestChapter'] ?? j['lastChapterNumber'])?.toString(),
      description: (j['description'] as String?)?.isEmpty == true
          ? null
          : j['description'] as String?,
    );
  }
}

class MangaChapter {
  final String id;
  final String provider;
  final String mangaId;
  final String number;
  final String? title;
  final String? volume;
  final String? language;
  final int? pages;
  final String? group;
  final String? externalUrl;
  final String? publishedAt;

  const MangaChapter({
    required this.id,
    required this.provider,
    required this.mangaId,
    required this.number,
    this.title,
    this.volume,
    this.language,
    this.pages,
    this.group,
    this.externalUrl,
    this.publishedAt,
  });

  bool get isExternal => externalUrl != null && externalUrl!.isNotEmpty;

  String get label =>
      title?.isNotEmpty == true ? 'Ch. $number · $title' : 'Ch. $number';

  static MangaChapter fromJson(
    Map<dynamic, dynamic> j, {
    String provider = '',
    String mangaId = '',
  }) => MangaChapter(
    id: (j['id'] ?? '').toString(),
    provider: (j['provider'] ?? provider).toString().toLowerCase(),
    mangaId: (j['mangaId'] ?? mangaId).toString(),
    number: (j['number'] ?? '').toString(),
    title: (j['title'] as String?)?.isEmpty == true
        ? null
        : j['title'] as String?,
    volume: j['volume'] as String?,
    language: j['language'] as String?,
    pages: j['pages'] is num
        ? (j['pages'] as num).toInt()
        : int.tryParse('${j['pages'] ?? ''}'),
    group: j['group'] as String?,
    externalUrl: (j['externalUrl'] as String?)?.isEmpty == true
        ? null
        : j['externalUrl'] as String?,
    publishedAt: j['publishedAt'] as String?,
  );
}

class MangaDetail extends MangaSummary {
  final String? author;
  final String? artist;
  final List<MangaChapter> chapters;

  const MangaDetail({
    required super.id,
    required super.provider,
    required super.title,
    super.altTitle,
    super.cover,
    super.rawCover,
    super.status,
    super.year,
    super.type,
    super.genres,
    super.contentRating,
    super.latestChapter,
    super.description,
    this.author,
    this.artist,
    this.chapters = const [],
  });

  MangaSummary get summary => MangaSummary(
    id: id,
    provider: provider,
    title: title,
    altTitle: altTitle,
    cover: cover,
    rawCover: rawCover,
    status: status,
    year: year,
    type: type,
    genres: genres,
    contentRating: contentRating,
    latestChapter: latestChapter,
    description: description,
  );

  static MangaDetail fromJson(
    Map<dynamic, dynamic> j, {
    String provider = '',
    String? resolvedCover,
  }) {
    final s = MangaSummary.fromJson(
      j,
      provider: provider,
      resolvedCover: resolvedCover,
    );
    return MangaDetail(
      id: s.id,
      provider: s.provider,
      title: s.title,
      altTitle: s.altTitle,
      cover: s.cover,
      rawCover: s.rawCover,
      status: s.status,
      year: s.year,
      type: s.type,
      genres: s.genres,
      contentRating: s.contentRating,
      latestChapter: s.latestChapter,
      description: s.description,
      author: (j['author'] as String?)?.isEmpty == true
          ? null
          : j['author'] as String?,
      artist: (j['artist'] as String?)?.isEmpty == true
          ? null
          : j['artist'] as String?,
      chapters: ((j['chapters'] as List?) ?? const [])
          .whereType<Map>()
          .map(
            (c) =>
                MangaChapter.fromJson(c, provider: s.provider, mangaId: s.id),
          )
          .toList(),
    );
  }
}

class MangaLibraryItem {
  final String id;
  final String provider;
  final String mangaId;
  final String title;
  final String cover;
  final String rawCover;
  final String status;
  final String? author;
  final String? altTitle;
  final String? contentRating;
  final String? lastChapterId;
  final String? lastChapterNumber;
  final int? lastPage;
  final int? updatedAt;

  const MangaLibraryItem({
    required this.id,
    required this.provider,
    required this.mangaId,
    required this.title,
    this.cover = '',
    this.rawCover = '',
    this.status = '',
    this.author,
    this.altTitle,
    this.contentRating,
    this.lastChapterId,
    this.lastChapterNumber,
    this.lastPage,
    this.updatedAt,
  });

  MangaSummary toSummary() => MangaSummary(
    id: mangaId,
    provider: provider,
    title: title,
    altTitle: altTitle,
    cover: cover,
    rawCover: rawCover,
    status: status,
    contentRating: contentRating,
    latestChapter: lastChapterNumber,
  );

  Show toShow() => toSummary().toShow();

  static MangaLibraryItem fromJson(
    Map<dynamic, dynamic> j, {
    String? resolvedCover,
  }) {
    final raw = (j['cover'] ?? '').toString();
    return MangaLibraryItem(
      id: (j['id'] ?? '').toString(),
      provider: (j['provider'] ?? '').toString().toLowerCase(),
      mangaId: (j['mangaId'] ?? '').toString(),
      title: (j['title'] ?? '').toString(),
      cover: resolvedCover ?? raw,
      rawCover: raw,
      status: (j['status'] ?? '').toString(),
      author: j['author'] as String?,
      altTitle: j['altTitle'] as String?,
      contentRating: j['contentRating'] as String?,
      lastChapterId: j['lastChapterId'] as String?,
      lastChapterNumber: j['lastChapterNumber']?.toString(),
      lastPage: j['lastPage'] is num ? (j['lastPage'] as num).toInt() : null,
      updatedAt: j['updatedAt'] is num ? (j['updatedAt'] as num).toInt() : null,
    );
  }
}

class MangaContinueItem {
  final String id;
  final String mangaId;
  final String provider;
  final String title;
  final String cover;
  final String rawCover;
  final String status;
  final String? chapterId;
  final String? chapterNumber;
  final int? page;
  final int? pageCount;

  const MangaContinueItem({
    required this.id,
    required this.mangaId,
    required this.provider,
    required this.title,
    this.cover = '',
    this.rawCover = '',
    this.status = '',
    this.chapterId,
    this.chapterNumber,
    this.page,
    this.pageCount,
  });

  double? get progress {
    final p = page;
    final c = pageCount;
    if (p == null || c == null || c <= 0) return null;
    return (p / c).clamp(0, 1).toDouble();
  }

  MangaSummary toSummary() => MangaSummary(
    id: mangaId,
    provider: provider,
    title: title,
    cover: cover,
    rawCover: rawCover,
    status: status.isEmpty ? null : status,
    latestChapter: chapterNumber,
  );

  Show toShow() => toSummary().toShow();

  static MangaContinueItem fromJson(
    Map<dynamic, dynamic> j, {
    String? resolvedCover,
  }) {
    final raw = (j['cover'] ?? '').toString();
    return MangaContinueItem(
      id: (j['id'] ?? '').toString(),
      mangaId: (j['mangaId'] ?? '').toString(),
      provider: (j['provider'] ?? '').toString().toLowerCase(),
      title: (j['title'] ?? '').toString(),
      cover: resolvedCover ?? raw,
      rawCover: raw,
      status: (j['watchlistStatus'] ?? j['status'] ?? '').toString(),
      chapterId: j['chapterId'] as String?,
      chapterNumber: j['chapterNumber']?.toString(),
      page: j['page'] is num ? (j['page'] as num).toInt() : null,
      pageCount: j['pageCount'] is num ? (j['pageCount'] as num).toInt() : null,
    );
  }
}

class MangaProgressRow {
  final String mangaId;
  final String chapterId;
  final String chapterNumber;
  final int page;
  final int pageCount;
  final int updatedAt;

  const MangaProgressRow({
    required this.mangaId,
    required this.chapterId,
    required this.chapterNumber,
    required this.page,
    required this.pageCount,
    required this.updatedAt,
  });

  bool get completed => pageCount > 0 && page >= pageCount;

  static MangaProgressRow fromJson(Map<dynamic, dynamic> j) => MangaProgressRow(
    mangaId: (j['mangaId'] ?? '').toString(),
    chapterId: (j['chapterId'] ?? '').toString(),
    chapterNumber: (j['chapterNumber'] ?? '').toString(),
    page: j['page'] is num ? (j['page'] as num).toInt() : 0,
    pageCount: j['pageCount'] is num ? (j['pageCount'] as num).toInt() : 0,
    updatedAt: j['updatedAt'] is num ? (j['updatedAt'] as num).toInt() : 0,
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
  final String source;
  final String encoding;

  SubTrack(
    this.language,
    this.label,
    this.url, {
    this.source = '',
    this.encoding = '',
  });

  bool get isOpenSub => source == 'opensub';

  static SubTrack fromJson(Map<dynamic, dynamic> j) => SubTrack(
    (j['language'] ?? '').toString(),
    (j['label'] ?? '').toString(),
    (j['url'] ?? j['src'] ?? '').toString(),
    source: (j['source'] ?? '').toString(),
    encoding: (j['encoding'] ?? '').toString(),
  );
}

class OpenSubLanguage {
  final String id;
  final String language;
  final String label;
  final int count;

  const OpenSubLanguage({
    this.id = '',
    this.language = '',
    this.label = '',
    this.count = 0,
  });

  static OpenSubLanguage fromJson(Map<dynamic, dynamic> j) => OpenSubLanguage(
    id: (j['id'] ?? '').toString(),
    language: (j['language'] ?? '').toString(),
    label: (j['label'] ?? '').toString(),
    count: (j['count'] as num?)?.toInt() ?? 0,
  );
}

class OpenSubFile {
  final String id;
  final String language;
  final String label;
  final String url;
  final String encoding;

  const OpenSubFile({
    this.id = '',
    this.language = '',
    this.label = '',
    this.url = '',
    this.encoding = '',
  });

  static OpenSubFile fromJson(Map<dynamic, dynamic> j) => OpenSubFile(
    id: (j['id'] ?? '').toString(),
    language: (j['language'] ?? '').toString(),
    label: (j['label'] ?? '').toString(),
    url: (j['url'] ?? '').toString(),
    encoding: (j['encoding'] ?? '').toString(),
  );
}

List<SubTrack> withOpenSubTrack(List<SubTrack> subs, SubTrack track) => [
  ...subs.where((s) => !s.isOpenSub),
  track,
];

SubTrack openSubTrackForFile(OpenSubFile f) {
  final raw = f.label.isNotEmpty
      ? f.label
      : (f.language.isNotEmpty ? f.language : 'Subtitles');
  final label = raw.startsWith('[Open Subs]') ? raw : '[Open Subs] $raw';
  return SubTrack(
    f.language.isNotEmpty ? f.language : 'en',
    label,
    f.url,
    source: 'opensub',
    encoding: f.encoding,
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
  final String hint;
  final String? image;

  Profile(
    this.id,
    this.name,
    this.owner,
    this.protected, {
    this.hint = '',
    this.image,
  });

  static Profile fromJson(Map<dynamic, dynamic> j) => Profile(
    (j['id'] ?? '').toString(),
    (j['name'] ?? '').toString(),
    j['owner'] == true,
    j['protected'] == true,
    hint: (j['hint'] ?? '').toString(),
    image: (j['image'] ?? j['cloudAvatar'] ?? j['avatar'])?.toString(),
  );
}

class AppNotification {
  final String id;
  final String name;
  final String? nativeName;
  final String? englishName;
  final String? thumbnail;
  final bool isTv;
  final bool isInfo;
  final String showId;
  final int? tmdbId;
  final String? mediaType;
  final String? episodeNumber;
  final int? season;
  final int? episode;
  final int? latestSeason;
  final int? latestEpisode;
  final String? latestEpisodeNumber;
  final int pendingCount;
  final int? airingAt;

  const AppNotification({
    required this.id,
    required this.name,
    this.nativeName,
    this.englishName,
    this.thumbnail,
    this.isTv = false,
    this.isInfo = false,
    required this.showId,
    this.tmdbId,
    this.mediaType,
    this.episodeNumber,
    this.season,
    this.episode,
    this.latestSeason,
    this.latestEpisode,
    this.latestEpisodeNumber,
    this.pendingCount = 1,
    this.airingAt,
  });

  String get displayTitle => TitlePrefs.display(name, nativeName, englishName);

  Show toShow() => Show(
    id: isTv ? '${tmdbId ?? showId}' : showId,
    name: name,
    englishName: englishName,
    nativeName: nativeName,
    thumbnail: thumbnail,
    type: isTv ? (mediaType ?? 'tv') : null,
  );

  static int? _int(Object? v) =>
      v is num ? v.toInt() : int.tryParse('${v ?? ''}');

  static AppNotification animeRelease(Map<dynamic, dynamic> j) =>
      AppNotification(
        id: '${j['id'] ?? ''}',
        name: '${j['name'] ?? ''}',
        nativeName: j['nativeName'] as String?,
        englishName: j['englishName'] as String?,
        thumbnail: j['thumbnail'] as String?,
        showId: '${j['showId'] ?? ''}',
        episodeNumber: '${j['episodeNumber'] ?? ''}',
        latestEpisodeNumber: j['latestEpisodeNumber']?.toString(),
        pendingCount: _int(j['pendingCount']) ?? 1,
      );

  static AppNotification animeInfo(Map<dynamic, dynamic> j) => AppNotification(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    nativeName: j['nativeName'] as String?,
    englishName: j['englishName'] as String?,
    thumbnail: j['thumbnail'] as String?,
    isInfo: true,
    showId: '${j['showId'] ?? ''}',
    episodeNumber: '${j['episodeNumber'] ?? ''}',
    airingAt: _int(j['airingAt']),
  );

  static AppNotification tvRelease(Map<dynamic, dynamic> j) => AppNotification(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    thumbnail: j['thumbnail'] as String?,
    isTv: true,
    showId: '${j['mediaId'] ?? ''}',
    tmdbId: _int(j['tmdbId']),
    mediaType: j['mediaType'] as String?,
    season: _int(j['season']),
    episode: _int(j['episode']),
    latestSeason: _int(j['latestSeason']),
    latestEpisode: _int(j['latestEpisode']),
    pendingCount: _int(j['pendingCount']) ?? 1,
  );

  static AppNotification tvInfo(Map<dynamic, dynamic> j) => AppNotification(
    id: '${j['id'] ?? ''}',
    name: '${j['name'] ?? ''}',
    thumbnail: j['thumbnail'] as String?,
    isTv: true,
    isInfo: true,
    showId: '${j['mediaId'] ?? ''}',
    tmdbId: _int(j['tmdbId']),
    mediaType: j['mediaType'] as String?,
    season: _int(j['season']),
    episode: _int(j['episode']),
    airingAt: _int(j['airingAt']),
  );
}

class SystemNotification {
  final String id;
  final String title;
  final String message;

  const SystemNotification({
    required this.id,
    required this.title,
    required this.message,
  });

  static SystemNotification fromJson(Map<dynamic, dynamic> j) =>
      SystemNotification(
        id: '${j['id'] ?? ''}',
        title: '${j['title'] ?? ''}',
        message: '${j['message'] ?? ''}',
      );
}
