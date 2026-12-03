import 'package:flutter/foundation.dart';

/// Bumped whenever something outside the visible screen may have changed
/// library data (continue watching, this week, notifications).
final ValueNotifier<int> libraryRevision = ValueNotifier<int>(0);

void bumpLibraryRevision() => libraryRevision.value++;
