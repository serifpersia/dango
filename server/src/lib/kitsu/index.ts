export {
  kitsuBatchGetStatuses,
  kitsuEpisodes,
  kitsuEpisodeMeta,
  kitsuLatestReleases,
  type KitsuEpisodeMeta,
  kitsuMetaByAnilistId,
  kitsuMetaByMalId,
  kitsuSearchAnime,
  kitsuSeasonal,
  kitsuSpotlight,
  kitsuTrending,
  kitsuTitlesByMalIds,
  type KitsuSearchOptions,
  type KitsuTitles,
} from './queries.js'
export { dedupeKitsuMedia, normalizeKitsuEntry } from './normalize.js'
