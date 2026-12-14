const _finishedStatuses = {
  'FINISHED',
  'ENDED',
  'COMPLETED',
  'CANCELED',
  'CANCELLED',
  'RELEASED',
};

bool isShowFinishedStatus(String? status) {
  final s = (status ?? '').trim().toUpperCase();
  return s.isNotEmpty && _finishedStatuses.contains(s);
}

int? pickTvSeason(List<int> seasonNumbers, {int? preferred, int? fallback}) {
  final seasons = seasonNumbers.where((n) => n != 0).toList();
  if (preferred != null && seasons.contains(preferred)) return preferred;
  if (fallback != null && seasons.contains(fallback)) return fallback;
  return seasons.isEmpty ? null : seasons.first;
}

int? nextSeasonNumber(List<int> seasonNumbers, int current, int? totalSeasons) {
  final sorted = seasonNumbers.where((n) => n != 0).toList()..sort();
  final idx = sorted.indexOf(current);
  if (idx >= 0 && idx < sorted.length - 1) return sorted[idx + 1];
  if (totalSeasons != null && totalSeasons > current) return current + 1;
  return null;
}
