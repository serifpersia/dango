import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/update_service.dart';

Future<void> maybeShowUpdatePrompt(BuildContext context) async {
  await UpdateService.cleanApkDownloads();
  final info = await UpdateService.check();
  if (info == null || !context.mounted) return;
  String? dismissed;
  try {
    dismissed = await DangoApi.I.getPref('update_dismissed_version');
  } catch (_) {}
  if (dismissed == info.version || !context.mounted) return;
  await showUpdateDialog(context, info);
}

Future<void> showUpdateDialog(BuildContext context, UpdateInfo info) async {
  final isAndroid = Platform.isAndroid;
  await showDialog<void>(
    context: context,
    builder: (ctx) {
      var busy = false;
      var progress = 0.0;
      String? message;

      void dismiss() {
        DangoApi.I
            .setPref('update_dismissed_version', info.version)
            .catchError((_) {});
        Navigator.of(ctx).pop();
      }

      return StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Row(
            children: [
              const Expanded(child: Text('Update available')),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close),
                onPressed: dismiss,
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Version ${info.version} is available. You have ${info.currentVersion}.',
              ),
              const SizedBox(height: 8),
              if (busy)
                LinearProgressIndicator(value: progress > 0 ? progress : null),
              if (message != null) ...[
                const SizedBox(height: 8),
                Text(message!, style: const TextStyle(color: Colors.orange)),
              ],
            ],
          ),
          actions: [
            TextButton(onPressed: dismiss, child: const Text('Close')),
            if (isAndroid)
              FilledButton(
                onPressed: busy
                    ? null
                    : () async {
                        final can = await UpdateService.canInstallApk();
                        if (!can) {
                          await UpdateService.openInstallSettings();
                          if (ctx.mounted) {
                            setState(
                              () => message = 'Allow app installs in Settings, then tap Update again.',
                            );
                          }
                          return;
                        }
                        setState(() => busy = true);
                        final path = await UpdateService.downloadApk(info, (p) {
                          if (ctx.mounted) setState(() => progress = p);
                        });
                        if (!ctx.mounted) return;
                        if (path == null) {
                          setState(() {
                            busy = false;
                            message = 'Download failed. Try again.';
                          });
                          return;
                        }
                        final ok = await UpdateService.installApk(path);
                        if (!ctx.mounted) return;
                        if (!ok) {
                          setState(() {
                            busy = false;
                            message = 'Could not open the installer.';
                          });
                          return;
                        }
                        Navigator.of(ctx).pop();
                      },
                child: const Text('Update'),
              )
            else
              FilledButton(
                onPressed: () async {
                  final uri = Uri.parse(updateReleasePage);
                  if (await canLaunchUrl(uri)) {
                    await launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                  dismiss();
                },
                child: const Text('Open releases'),
              ),
          ],
        ),
      );
    },
  );
}
