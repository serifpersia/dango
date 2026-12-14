import 'package:material_ui/material_ui.dart';

enum AppContentType { anime, asmr, tv, manga }

class AppContentScope extends InheritedWidget {
  final AppContentType contentType;
  final ValueChanged<AppContentType> setContentType;
  final String searchQuery;
  final ValueChanged<String> setSearchQuery;
  const AppContentScope({
    super.key,
    required this.contentType,
    required this.setContentType,
    required this.searchQuery,
    required this.setSearchQuery,
    required super.child,
  });

  static AppContentScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppContentScope>()!;

  static AppContentScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppContentScope>();

  @override
  bool updateShouldNotify(AppContentScope old) =>
      contentType != old.contentType || searchQuery != old.searchQuery;
}
