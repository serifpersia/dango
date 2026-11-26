# dango_app — Flutter Rewrite Plan

This document is the product + API contract for rewriting the PoC (`lib/main.dart`) into a real
native dango client. It was produced by analyzing `server/src` (Hono + tRPC backend) and
`client/src` (Preact web app). The backend API is the source of truth; the web app defines the
product scope.

Today the Flutter app talks to an externally hosted dango server (`http://<host>:<port>`).
Later it will bundle the Node server itself (see §9) — the API layer must be written so that
only the base URL changes when that happens.

---

## 1. What dango is (product summary)

Four parallel products under one shell, each with its own library, progress model, discovery
surface and player:

| Domain | Discovery | Library | Progress unit | Player |
|---|---|---|---|---|
| **Anime** | AniList-backed catalog (trending/seasonal/schedule/search/mature) | Watchlist | episode + seconds | video (HLS) |
| **Manga** | Provider-backed (MangaDex, mangapill, …) | Reading list | chapter + page | image reader |
| **TV & Movies** | TMDB-backed | TV watchlist | season + episode + seconds | video (HLS/iframe) |
| **ASMR** | jasmr (DLsite RJ codes) | Listening list | track + seconds | audio |

Cross-cutting: per-profile isolation, mature-content consent gate, watchlist statuses, queue
(anime), continue-X rails on home, episode/track notifications, tracker sync (AniList/MAL),
Insights stats dashboard, Discord presence (server-side), watch-along rooms, cloud sync
(GitHub/Drive/Rclone — server-side only, mobile just displays status).

---

## 2. Server API planes

One server, two planes, same port:

1. **tRPC v11** at `/api/trpc/*` — the bulk of the app logic.
2. **REST/Hono** under `/api/*` — auth, profiles, proxies, imports, health, SSE.

### 2.1 tRPC calling convention (no tRPC client library needed)

The web client uses `httpBatchLink`, but batching is **not required**. A Flutter client can call
procedures directly:

- **Query:** `GET /api/trpc/<router.proc>?input=<urlencoded JSON>`
  e.g. `/api/trpc/data.popularList?input={"0":{"sort":"TRENDING_DESC","page":1,"size":20}}`
  (batch form; single form is `?input={"sort":...}` — both are accepted by tRPC v11; the web
  client always sends batch form, so **use batch form** to stay identical to the proven path:
  `input={"0":{...}}` and read `body[0].result.data`).
- **Mutation:** `POST /api/trpc/<router.proc>?batch=1` with body `{"0":{...input}}`.
- **Response:** `[ { "result": { "data": ... } } ]` or
  `[ { "error": { "message", "data": { "code", "httpStatus", "cause" } } } ]`.
- Inputs are validated server-side by a custom validator; unknown keys are silently ignored,
  some stringy numbers are coerced. Episode numbers are **strings** (`"12"`, `"12.5"`).

### 2.2 REST endpoints (index)

| Method & path | Auth | Purpose |
|---|---|---|
| `GET /api/health` | public | readiness probe → `{status:'ok',ready:true}` or 503 + `x-dango-not-ready:1` |
| `GET /api/auth/app-status` | public | `{hasPassword, isAuthenticated, port}` |
| `POST /api/auth/app-login` | public | `{password}` → sets `dango_lan_auth` cookie |
| `POST /api/auth/app-logout` | public | revoke LAN session |
| `POST /api/auth/app-setup` | owner+loopback | set/clear app password |
| `GET /api/profiles/status` | LAN | `{profiles: Profile[], current: Profile\|null}` |
| `POST /api/profiles/login` | LAN | `{id, password}` → sets `dango_profile` cookie (429 after 10 fails/5min) |
| `POST /api/profiles/logout` | LAN | clear profile cookie |
| `POST /api/profiles/create` | LAN | `{name, password, ownerPassword?}` |
| `GET /api/profiles/current` | LAN+Profile | current profile + `image` |
| `POST /api/profiles/update` | LAN+Profile | rename / change password / avatar (data-URL ≤2MB) |
| `POST /api/profiles/reset-password` | owner | `{id, password?}` |
| `POST /api/profiles/delete` | owner | `{id, confirm:true}` |
| `GET /api/profiles/avatar/:id` | LAN | image bytes (no profile cookie needed) |
| `GET /api/providers` | LAN+Profile | provider catalog (`{id,label,kind,modes,loaded,…}`), 5-min cache |
| `GET /api/proxy` | LAN+Profile | HLS/media proxy (`url`,`referer`,`origin`,`ua`,`cookie`,`scrape=1`,`cf=1`,`variant`) |
| `GET /api/subtitle-proxy` | LAN+Profile | subtitle → normalized WebVTT (SRT/ASS/HLS-playlist input) |
| `GET /api/image-proxy` | LAN+Profile | image proxy w/ cache (`url`,`referer`,`ua`,`cf=1`,`strict=1`) |
| `GET /api/embed-proxy` | LAN+Profile | patched embed HTML for iframe sources |
| `GET /api/resolve` | LAN+Profile | redirect resolver → `{finalUrl}` |
| `GET /api/tv/stream-proxy` | LAN+Profile | TV HLS proxy (`url`,`referer`,`provider`,`#v=N`) |
| `GET /api/tv/embed/:provider/:type/:tmdbId` | LAN+Profile | TV embed URL → `{url\|null,error?}` |
| `GET /api/tracker/activity` | LAN+Profile | **SSE**: `tracker-activity {provider,updating}`, ping 20s |
| `POST /api/import/mal-xml` | LAN+Profile | multipart, **SSE progress** (`progress`,`complete`) |
| `POST /api/import/mal-xml-manga` | LAN+Profile | multipart → JSON `{imported,skipped}` |
| `GET /api/backup-db` | LAN+Profile | JSON backup of all 4 DBs |
| `POST /api/restore-db` | LAN+Profile | multipart upload, destructive restore |
| `POST /api/database/clear` | LAN+Profile | `{confirm:true}` wipe library tables |
| `GET /api/tracker/mal/callback`, `/api/tracker/anilist/callback` | LAN+Profile | OAuth redirect landing (browser flows) |

### 2.3 Auth model — what every request must carry

1. **No app password set** (`app-status.hasPassword === false`): LAN auth disabled. This is the
   PoC state today.
2. **App password set:** every request needs `Cookie: dango_lan_auth=<token>` **or**
   `Authorization: Bearer <token>`. Get the token from `POST /api/auth/app-login`
   (it also sets the cookie; capture the token from the `Set-Cookie` header for the bearer path).
3. **Profile:** default profile is unprotected → implicit access with no cookie (current state).
   Once passwords exist, login via `POST /api/profiles/login` and carry
   `Cookie: dango_profile=<token>` on every request.
4. **Consistency header:** send `x-dango-profile-id: <id>` on every request once a profile is
   known (mismatch → `409 PROFILE_CHANGED`). For URLs that can't carry headers (images, SSE)
   use `?_profile=<id>` instead. LAN auth has **no** query-param fallback — cookie/bearer only.
5. **Provider headers:** `x-animepahe-ua`/`x-animepahe-cookie`, `x-jasmr-ua`/`x-jasmr-cookie`
   must be persisted and re-sent on provider calls (web app stores these per profile).

**Client implementation:** an HTTP client with a persistent cookie jar (secure storage) +
interceptors that add `x-dango-profile-id` and the bearer token. Cookies alone are sufficient
since all responses `Set-Cookie` correctly; bearer is a convenience.

### 2.4 Error handling map (handle once in the API layer)

| Signal | Meaning | Client action |
|---|---|---|
| `503` + `x-dango-not-ready: 1` | booting / syncing | retry w/ backoff (web: 3×, 500/1000/2000ms; POSTs rejected during boot sync) |
| `401 {"error":"LAN_AUTH_REQUIRED"}` / tRPC `cause.code='LAN_AUTH_REQUIRED'` | app password gate | show LAN unlock screen |
| `401 PROFILE_AUTH_REQUIRED` | profile required | show profile picker/login |
| `409 PROFILE_CHANGED` | profile switched elsewhere | wipe local caches, re-login |
| `403` + `cause {code:'AUTH_REQUIRED', provider}` | provider needs cookies (animepahe, jasmr) | provider re-auth flow (capture UA+cookie in webview, set `x-<provider>-*` headers) |
| `429` | login lockout / rate limit | surface message |
| tRPC `error.message` otherwise | feature-level error | surface |

### 2.5 Readiness & CORS notes

- Native apps send no `Origin` header → CORS cross-site rejection doesn't apply.
- The server may be down/restarting: connection refused ≠ server error; show "server offline"
  state and offer a reconnect + edit-server-address action (reuse the PoC startup dialog).

---

## 3. tRPC procedure inventory (by domain)

Auth legend: **P** = protected (LAN), **O** = owner (LAN + owner profile). There are **no public
procedures**. Full input/output shapes for the important ones are in §5; this is the index.

### data (anime catalog + player) — P
- `data.search` `{query?, page?, limit?≤50, sortBy?, type?, status?, season?, year?, country?, genres?, excludeGenres?, excludeTags?, minScore?, minEpisodes?, adult?}` → `Show[]`
- `data.popularList` `{sort? 'TRENDING_DESC'|'POPULARITY_DESC', page?, size?≤50}` → `Show[]`
- `data.latestReleases` `{format?, page?, size?≤50}` → `Show[]`
- `data.seasonal` `{page?, size?, format?}` → `Show[]`
- `data.schedule` `{date 'YYYY-MM-DD', format?}` → `Show[]`
- `data.spotlight` → `Show[]` (banner carousel)
- `data.genresAndTags` → `{genres[], tags[]}`
- `data.showMeta` `{id}` → `Show | {}`
- `data.episodes` `{showId, mode 'sub'|'dub', provider?}` → `{episodes: string[]}` (+provider extras)
- `data.video` `{showId, episodeNumber, mode?, provider?}` → `VideoSource[]`
- `data.skipTimes` `{showId?, episodeNumber?}` → AniSkip passthrough
- `data.anilistStatus` → `{available, wasDownAtBoot}`
- `data.systemNotifications` → `[{id,type,title,message,icon,createdAt}]`
- Mature: `data.matureSearch`, `data.matureFilters`, `data.matureResolve` `{title}`, `data.matureAllocate` (mutation)

### watchlist (anime library) — P
- `watchlist.list` `{status?, page?, limit? 10–100, showMature?, query?, type?, season?, year?, genres?, excludeGenres?, sortBy?, titlePreference?}` → `{data: WatchlistRow[], total, page, limit}`
- `watchlist.check` `{showId}` → `{inWatchlist, status}`
- `watchlist.add` `{id, name, status?, thumbnail?, nativeName?, englishName?, type?, isAdult?}`
- `watchlist.remove` `{id}` / `removeMany` `{ids}`
- `watchlist.setStatus` `{id, status}` / `batchStatus` `{ids, status}`
- `watchlist.continueWatchingAll` `{page, limit, filters…}` → combined continue-watching rows
- `watchlist.queueSuggested` `{showId}` → `{showId, episodeNumber, resumeTime}`
- `watchlist.queueRemaining` `{showId}` → `{showId, episodes[]}`

### progress (anime episodes) — P
- `progress.getEpisode` `{showId, episodeNumber}` → `{currentTime, duration}`
- `progress.getWatchedEpisodes` `{showId}` → `string[]`
- `progress.updateProgress` `{showId, episodeNumber, currentTime?, duration?, +show meta…}` (≥80% = complete; also drives tracker push + Discord presence)
- `progress.resetProgress` `{showId, episodeNumber}`

### queue — P
- `queue.list` → ordered rows; `queue.add` `{showId, episodeNumber,…}` (toggle); `addBatch`; `remove`; `removeMany`; `clear`; `reorder` (array input)

### continueWatching — P
- `remove` `{showId}`, `removeMany` `{ids}`, `thisWeek`, `adultCount`, `purgeAdult`

### notifications — P
- `list` → undismissed aired episodes; `dismiss` `{showId, episodeNumber}`; `clearAll` `{showId?}`

### discovery — P
- `status` → `{running, state, total, done, lastRunAt}`; `refresh` (mutation)

### insights — P
- `summary` → stats (hours/episodes/completion/persona/heatmap data…)
- `genreCards` → ranked genre cards; `recommendations` `{refresh?}` → AniList candidates

### manga — P
- `manga.trending` → top 6; `manga.search` `{provider?, q?, page?, limit?≤50, sort?, status?, type?, rating?, mature?}` → `{items, hasNext, provider}`
- `manga.info` `{provider, id}` → `MangaDetail` (chapters[]); `manga.pages` `{provider, id}` → `{pages: string[]}` (load via `/api/proxy` w/ provider referer)

### mangaLibrary / mangaProgress — P
- Factory: `list/ids/check/add/remove/removeMany/setStatus/batchStatus` + `mangaLibrary.entry` `{id}`, `mangaLibrary.link` `{id, anilistId}`
- `mangaProgress.byManga` `{mangaId}` → rows; `mangaProgress.save` `{mangaId, chapterId, chapterNumber?, page?, pageCount?, +meta}` (also updates library lastChapter/lastPage); `continueReading` `{limit?}`; `remove/removeMany/adultCount/purgeAdult`

### tv (TMDB) — P
- `tv.search` `{q?, page?, type multi|tv|movie, genre?, year?, sortBy?}` → TMDB-shaped payload
- `tv.trending` `{mediaType?, timeWindow?, page?}`
- `tv.details` `{type, id}` → details + seasons; `tv.episodes` `{id, season}` → episode list
- `tv.subtitles` `{type, tmdbId, season?, episode?}` → vidy.st list (pipe through `/api/subtitle-proxy`)
- `tv.sources` `{provider, type, tmdbId, season?, episode?, server?, title?, year?, imdbId?, totalSeasons?}` → `{sources[], embedUrl?, referer, servers?, valid}`

### tvLibrary / tvProgress — P
- Factory + `tvProgress.getByMedia` `{mediaId}`; `latest` `{mediaId, season?, episode?}`; `save` `{mediaId, season?, episode?, currentTime?, duration?, completed?, +meta}` (auto-complete ≥80%); `continueWatching`; `remove/removeMany/adultCount/purgeAdult`

### asmr / asmrLibrary / asmrProgress — P
- `asmr.browse` `{q?, page?, sort?, rating?}` → `{shows, hasNext}`; `asmr.work` `{rj}` → `{rjCode, description, tracks: VideoLink[], images, chapters}`
- `asmrProgress.getByWork` `{workId}`; `save` `{workId, trackIndex?, trackLabel?, currentTime?, duration?, +meta}`; `continueListening`; factory library with RJ-code ids

### tracker — P
- `tracker.status` → AniList/MAL connection state; `anilistAuth` `{token?|code?,redirectUri?}`; `anilistDisconnect`; `sync` `{provider}` → two-way merge
- MAL: `malConfig`/`malSaveConfig`/`malClearConfig`/`malLogin` `{redirectUri}` → `{url}` (open in browser)/`malDisconnect`
- Imports: `anilistImport` `{username?, erase?}`; `malImport` `{username?, erase?}`; manga: `mangaImport`, `mangaSync` `{direction}`, `mangaMalImport`, `mangaMalSync`
- (SSE progress for XML import via REST, §2.2)

### settings — P (some O)
- `getByKey` `{key}` → `{value}` (falls back to defaults); `set` `{key, value}` (`discord*` = owner; tracker credential keys rejected)
- `watchAlong` → `{workerUrl}`; `translate` `{texts, source?, target?}` → `{translations}`
- Offline DB: `offlineDbInfo` (query), `setOfflineDbAutoUpdate` (O), `triggerOfflineDbUpdate` (O)
- `malImportCancel`

### auth (sync/server config) — P (some O)
- Google/GitHub/Rclone sync: `googleAuth`, `googleLogin` (mutation, open URL in browser), `user`, `logout`, `saveGoogleAuth`, `githubStatus/Start/Poll/Logout`, `saveGithubAuth`, `rcloneSettings` (O), `saveRclone` (O), `syncSettings`, `saveSyncProvider`
- Server admin: `setServerPort` (O), `allowedOrigins` (O), `setAllowedOrigins` (O)

### discord — O (owner only)
- `pageStatus`, `heartbeat`, `clear`, `asmrPresence/mangaPresence/tvPresence`, `gatewayStatus/Save/Remove`. Mobile can ignore initially (presence is server-driven via `progress.updateProgress`).

### Realtime
- SSE `/api/tracker/activity` (cookies only; append `?_profile=<id>` for profile check)
- SSE progress on `/api/import/mal-xml`
- Watch-along: external Cloudflare worker, `wss://<worker>/rooms/<id>/ws` subprotocol `['dango-watch-along', token]` — see §8.
- No tRPC subscriptions anywhere; the web app polls.

---

## 4. Core data models

### `Show` — the central anime model (from AniList mappers; used by all catalog endpoints)

```ts
{
  _id: string            // == id (kept for legacy)
  id: string             // AniList id string, or 'mal-<n>' fallback, or 'dango-mt-<uuid>' mature temp
  name: string           // romaji || english || native
  names?: { romaji?, english?, native?, synonyms? }
  nativeName?, englishName?: string
  thumbnail?: string     // proxy through /api/image-proxy
  bannerImage?: string
  description?: string   // HTML stripped
  type?: string          // TV, TV_SHORT, MOVIE, SPECIAL, OVA, ONA, MUSIC
  episodeCount?, episodeDuration?, episodeNumber?
  availableEpisodesDetail?: { sub?, dub?, raw?: string[] }
  averageScore?: number|null    // 0–100
  score?: number|null           // /10
  year?, isAdult?, rating?, status?   // FINISHED|RELEASING|NOT_YET_RELEASED|CANCELLED|HIATUS
  genres?: {name}[], tags?, studios?
  airedStart?, airedEnd?, country?, season? {season,title,year}
  nextAiring?: {episode, timeUntilAiring}, nextEpisodeAirDate?, airTime?
}
```

### Video resolution (anime)

```ts
VideoSource[] = [{
  sourceName: string
  type?: 'player'|'iframe'
  actualEpisodeNumber?: string
  links: [{ resolutionStr: string, link: string, hls: boolean, headers?: {Referer,…} }]
  subtitles?: [{ language, label, url }]
}]
```

- `hls: true` links → play via `/api/proxy?url=<link>&referer=<headers.Referer>` (server rewrites
  the whole HLS tree — segments must stay on the proxy or CDNs 403).
- `type: 'iframe'` sources → webview + `/api/embed-proxy`; end-of-video arrives as
  `postMessage {type:'ANI_WEB_MEDIA_ENDED'}`.
- `subtitles[].url` → `/api/subtitle-proxy?url=…` (always returns WebVTT).
- `id` forms to expect: numeric/AniList, `mal-<n>`, `dango-mt-<uuid>` (mature). Never parse;
  treat as opaque strings.

### Manga

```ts
MangaDetail = { id, provider, title, altTitle?, cover, status?, year?, type?, genres?,
  contentRating?, latestChapter?, description?, author?, artist?,
  chapters: [{ id, provider, mangaId, number: string, title?, volume?, language?, pages?, group?, externalUrl?, publishedAt? }] }
manga.pages → { pages: string[] }   // images via /api/proxy with provider referer
```

Library id format `<provider>:<mangaId>`. Statuses: `Reading|Completed|On-Hold|Dropped|Planned`.

### TV / Movies

TMDB passthrough shapes (`tv.search/details/episodes`); library id `tv:<tmdbId>` / `movie:<tmdbId>`;
`mediaId` = `'tv:123'`/`'movie:123'`. Play via `tv.sources` → HLS through `/api/tv/stream-proxy`
or embed URL through webview + `/api/resolve`.

### ASMR

Work id = RJ code. `asmr.work.tracks` are HLS links → `/api/proxy`. Statuses
`Listening|Completed|On-Hold|Dropped|Planned`.

### Profile

`{ id, name, owner: bool, protected: bool, avatar: '/api/profiles/avatar/<id>?v=N'|null, cloudAvatar }`.

### Provider catalog item

`{ id, label, version, mature, kind: 'anime'|'manga'|'tv'|'asmr', modes: ['sub'|'dub'], browse?, enabledByDefault, loaded, remote, error? }` — `loaded:false` ⇒ render disabled. Provider
code is remote; `/api/providers` is the only source of truth.

---

## 5. Essential flows (client-side behavior spec)

### 5.1 Boot sequence
1. Load saved server URL (startup dialog if unset — already in PoC).
2. `GET /api/health` until `ready:true` (handle 503 + not-ready retries, offline state).
3. `GET /api/auth/app-status` → LAN unlock screen if password set & unauthenticated.
4. `GET /api/profiles/status` → profile picker if required (multiple profiles / protected default).
5. Fetch `/api/providers` → cache.
6. Enter Home.

### 5.2 Home (per content type)
- **Anime:** Continue-Watching rail (`watchlist.continueWatchingAll`), Queue rail (`queue.*`),
  tabs Latest Releases / Current Season / Trending (`data.latestReleases/seasonal/popularList`),
  This Week (`continueWatching.thisWeek`), Schedule (`data.schedule`), Spotlight banner.
- **Manga:** Continue Reading (`mangaProgress.continueReading`) + Trending (`manga.trending`).
- **TV:** Continue Watching (`tvProgress.continueWatching`) + Trending (`tv.trending`).
- **ASMR:** Continue Listening (`asmrProgress.continueListening`) + spotlight from `asmr.browse`.

### 5.3 Anime detail → play
1. `data.showMeta {id}` (+ `watchlist.check`) → detail UI: banner, poster, meta, genres,
   Start Watching / Add to Watchlist / queue options.
2. Player loads in parallel: `data.episodes` (episode list + watched marks from
   `progress.getWatchedEpisodes`), `data.video {showId, episodeNumber, mode, provider}`
   → sources; `progress.getEpisode` → resume; `data.skipTimes` → intro/outro.
3. Source pick: filter by mode (sub/dub), honor `preferredSource` setting, sort links by
   resolution desc. `AUTH_REQUIRED` → provider cookie flow.
4. Playback through `/api/proxy`; subtitles through `/api/subtitle-proxy`.
5. Progress: save every ~5s + on pause/unload/seek/complete
   (`progress.updateProgress` with full show meta — it also drives tracker sync + presence).
   ≥80% = watched; >5s = resumable. Completion modal → move to Completed (`watchlist.setStatus`)
   or next episode. Next-episode prefetch at ≤60s remaining. Queue auto-advance with 2s countdown.
6. Skip buttons for OP/ED from `data.skipTimes`; auto-skip if `autoSkipEnabled`.

### 5.4 Manga reading
`manga.search` → `manga.info` (chapters) → `manga.pages` → reader (vertical strip + paged modes).
Images via `/api/proxy?url=…&referer=<provider referer>`. Save progress on page change
(debounced ~800ms) via `mangaProgress.save`; resume at saved chapter/page.

### 5.5 TV
`tv.search` → `tv.details` (season selector) → `tv.episodes` → `tv.sources` → play via
`/api/tv/stream-proxy` (or embed webview). Subtitles from `tv.subtitles` → subtitle-proxy.
Per-episode progress `tvProgress.save`; auto-advance across seasons; same completion/resume rules.

### 5.6 ASMR
`asmr.browse` → `asmr.work` → audio player (track list, chapters, images). Per-track
`asmrProgress.save`/resume. JP↔EN translation via `settings.translate` (cache 7 days locally).

### 5.7 Libraries
Identical pattern ×4: status tabs (All / Continue X / statuses), search, sort, bulk manage,
remove-with-confirm, adult purge tools. Endpoints: `watchlist.*`, `mangaLibrary.*`,
`tvLibrary.*`, `asmrLibrary.*`.

### 5.8 Trackers
Connect AniList/MAL (browser OAuth — MAL login URL from `tracker.malLogin` opened externally,
AniList token paste or OAuth), import by username/XML (SSE progress), two-way sync
(`tracker.sync`, `mangaSync`, `mangaMalSync`), set active tracker
(`active_tracker_provider` setting). Playback auto-updates the active tracker server-side.

### 5.9 Settings (flutter parity target)
- Profile management (avatar, name, password, switch, create — owner flows).
- Appearance: theme (Taro/Sakura/Mochi), title preference, low-end mode, watched overlay.
- Player defaults: preferred source, autoplay, auto-skip, subtitles on/off + style.
- Watchlist prefs: skip remove confirm, ignore-adult, continue-X watchlist-only.
- Server tab (owner): LAN lock, port, allowed origins.
- Sync tab: provider selector + connection status for GitHub/Drive/Rclone.
- Database tab (owner): backup/restore, offline DB, danger zone.
- Mature consent gate (local, global).

---

## 6. Flutter architecture proposal

```
lib/
  main.dart                 app entry, boot sequence
  core/
    api/
      server_config.dart    base URL persistence (startup dialog)
      trpc_client.dart      tRPC query/mutation over http, batch form, error envelope → typed exceptions
      auth_interceptor.dart cookie jar + x-dango-profile-id + bearer
      retry.dart            503 not-ready / offline backoff
    models/                 Show, VideoSource, MangaDetail, library rows, Profile, … (json_serializable)
    settings/               profile-scoped local prefs (mirror web localStorage keys)
  features/
    boot/                   server dialog, LAN unlock, profile picker
    home/                   rails per content type (shared rail widgets)
    anime/                  detail, episodes, player
    manga/                  browse, detail, reader
    tv/                     search, detail, player (reuse anime player core)
    asmr/                   browse, detail, audio player
    library/                parameterized list page ×4
    search/
    queue/
    notifications/
    trackers/
    insights/
    settings/
    watch_along/
  players/
    video_player.dart       media_kit engine wrapper (already integrated)
    audio_player.dart       ASMR
    reader/                 manga reader
```

Key decisions:
- **State:** Riverpod (code-gen) — matches per-profile scoping naturally; providers keyed by
  profile id; invalidate on `409 PROFILE_CHANGED`.
- **HTTP:** `dio` + cookie jar (`cookie_jar` + `path_provider` persistence) OR plain `http` +
  manual token store. tRPC responses parsed with defensive `jsonDecode` — provider shapes drift
  with the remote registry.
- **Player:** media_kit (already a dependency, works on Android/desktop). HLS via mpv handles
  `#EXT-X-DISCONTINUITY` fine; but playlists MUST come from `/api/proxy` (rewritten).
- **WebView:** `webview_flutter` for iframe-embed sources + OAuth flows (MAL/AniList/Google).
- **SSE:** `eventsource`-style manual `http` stream parse for `/api/tracker/activity` and MAL
  import progress, with cookie header.
- **Secure storage:** `flutter_secure_storage` for LAN/profile tokens, provider cookies.
- **Content type switching:** bottom nav / drawer equivalent of the web content-type tabs; each
  domain is a feature module sharing parameterized widgets (cards, rails, library list, progress
  persistence).

### Mature content
Global consent flag (local, per profile scope) gating: adult search params, `/mature` surface,
manga rating ≥ erotica, ASMR R-18/R-15, TV adult. Blur/warning modal before first exposure.

---

## 7. Build phases

| Phase | Scope |
|---|---|
| **0 — Foundation** | server config dialog (done), health/retry layer, auth interceptor, tRPC client + error envelope, models for `Show`/profile, boot sequence, theming |
| **1 — Anime core** | Home rails (trending/seasonal/latest + continue-watching), search + filters, detail page, episode list, **player**: `data.video` → proxy → media_kit, subtitles via subtitle-proxy, resume + progress saving, skip times |
| **2 — Library** | watchlist CRUD + statuses, bulk actions, queue + auto-advance, notifications, continue-watching management |
| **3 — Manga** | browse/search, detail, reader (strip + paged), per-page progress, reading list |
| **4 — TV & Movies** | TMDB search/detail/seasons, TV player (stream-proxy + webview embed fallback), TV watchlist + progress |
| **5 — ASMR** | browse, work detail, audio player, listening list, translate |
| **6 — Accounts & sync** | LAN auth UI, profile picker/management, mature consent, tracker connect/import/sync (+SSE progress), settings tabs, server admin (owner) |
| **7 — Extras** | insights dashboard, watch-along rooms (worker WS protocol), discovery, system notifications |
| **8 — Embedded server** | bundle Node + dango server (see §9) |

Each phase ships a usable app; Phase 1 is the "real dango on Android" milestone.

---

## 8. Watch-along protocol (for Phase 7)

Worker URL from `settings.watchAlong`. REST: `POST /rooms {selection, position, playing, rate}`
→ `201 {id, hostToken, guestToken}`; invite format `roomId.token`. WS:
`wss://<worker>/rooms/<id>/ws`, subprotocols `['dango-watch-along', token]`. Client sends
`name`, `ping {sentAt}`, `status`, host-only `update {selection, position, playing, rate}`, `end`.
Server sends `joined`, `state` (full room snapshot incl. members), `pong {offset, latency}`.
Guests apply host state: seek if drift >1.25s (playing) / 0.15s (paused); rate ±3% when drift
>0.15s. 16 connections max, 6h expiry. Direct HLS sources only (no iframe hosts).

---

## 9. Embedded server (later)

Current constraint: the Flutter app is a thin client to a hosted server. Plan (Phase 8):
- Ship the `server/` build + Node runtime as Android assets (same approach as `android-app/`'s
  Termux payload: per-ABI node binary copied to `jniLibs` as `libnode.so`, payload extracted to
  app files dir on first run, `ProcessBuilder` spawn, health-poll `GET /api/health`).
- Reuse `android-app/build.gradle.kts` patterns: `syncPayload`/`syncNodeBinary` tasks,
  per-ABI flavors (`arm64-v8a`, `armeabi-v7a`).
- API layer unchanged: base URL becomes `http://127.0.0.1:<port>`; keep the remote-server
  dialog for LAN mode (device server ↔ PC server toggle).
- Open issues: port selection/conflicts on device, battery/doze (foreground service), storage
  footprint of the payload, keeping `server/dist` + `node_modules` pruning to a minimal tree.

---

## 10. Server-side gotchas checklist

1. Retry `503` + `x-dango-not-ready: 1` with backoff; POSTs rejected during boot sync.
2. `409 PROFILE_CHANGED` → wipe caches, re-login.
3. Distinct 401s: `LAN_AUTH_REQUIRED` vs `PROFILE_AUTH_REQUIRED` → different screens.
4. `403` + `cause.provider` → provider re-auth (animepahe/jasmr cookie capture).
5. All ids are opaque strings (`mal-…`, `dango-mt-…`, `tv:…`, `RJ…`, `<provider>:…`).
6. Episode numbers are strings, sometimes `"12.5"` — parseFloat for sorting only.
7. Never fetch media URLs directly — always through the proxy endpoints (referer/HLS rewriting
   is server-side; direct = 403 or cookie leaks).
8. `/api/providers` entries with `loaded:false` are disabled, not hidden.
9. SSE needs cookie auth + `?_profile=<id>`; no bearer/query fallback for LAN auth.
10. Timestamps: SQLite `CURRENT_TIMESTAMP` strings (UTC) except library `updatedAt` (unix seconds).
