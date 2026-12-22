import 'dart:io';

import 'api.dart';
import 'managed_server.dart';

const uiModeKey = 'ui_mode';

bool get canEmbedWebUi => Platform.isAndroid;

String get webUiUrl {
  final base = DangoApi.I.baseUrl ?? 'http://127.0.0.1:3000';
  if (!Platform.isAndroid && ManagedServer.mode != 'prod') {
    return 'http://localhost:5173';
  }
  return base;
}

Future<List<String>> lanWebUiUrls() async {
  final port = Uri.parse(webUiUrl).port;
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
  );
  return [
    for (final interface in interfaces)
      for (final address in interface.addresses)
        if (!address.isLoopback && !address.isLinkLocal)
          'http://${address.address}:$port',
  ];
}
