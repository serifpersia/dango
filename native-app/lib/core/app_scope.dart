import 'package:material_ui/material_ui.dart';

enum AppContentType { anime, asmr, tv }

class AppContentScope extends InheritedWidget {
  final AppContentType contentType;
  final ValueChanged<AppContentType> setContentType;
  const AppContentScope({
    super.key,
    required this.contentType,
    required this.setContentType,
    required super.child,
  });

  static AppContentScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppContentScope>()!;

  @override
  bool updateShouldNotify(AppContentScope old) =>
      contentType != old.contentType;
}
