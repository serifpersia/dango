import 'dart:io';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/managed_server.dart';
import '../core/update_service.dart';

Future<void> maybeShowUpdatePrompt(BuildContext context) async {
  await UpdateService.cleanApkDownloads();
  final info = await UpdateService.check();
  if (info == null || !context.mounted) return;
  await showUpdateDialog(context, info);
}

Future<void> _quitForUpdate() async {
  try {
    await ManagedServer.stop(url: DangoApi.I.baseUrl);
  } catch (_) {}
  exit(0);
}

Future<void> showUpdateDialog(BuildContext context, UpdateInfo info) async {
  final isAndroid = Platform.isAndroid;
  final isDesktop = Platform.isWindows || Platform.isLinux;
  final canDesktopUpdate = isDesktop && !kDebugMode && info.desktopUrl != null;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) {
      var busy = false;
      var failed = false;
      var progress = 0.0;
      String? message;

      void dismiss() {
        Navigator.of(ctx).pop();
      }

      return StatefulBuilder(
        builder: (context, setState) => PopScope(
          canPop: !busy,
          child: AlertDialog(
            title: const Text('Update available'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Version ${info.version} is available. You have ${info.currentVersion}.',
                ),
                const SizedBox(height: 8),
                if (busy) ...[
                  Semantics(
                    value: progress > 0 ? '${(progress * 100).round()}%' : null,
                    child: LinearProgressIndicator(
                      value: progress > 0 ? progress : null,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    progress > 0
                        ? '${(progress * 100).round()}%'
                        : 'Starting...',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    message!,
                    style: TextStyle(
                      color: failed
                          ? Theme.of(context).colorScheme.error
                          : Theme.of(context).colorScheme.tertiary,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: busy ? null : dismiss,
                child: const Text('Close'),
              ),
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
                          setState(() {
                            busy = true;
                            failed = false;
                            message = null;
                          });
                          final path = await UpdateService.downloadApk(info, (
                            p,
                          ) {
                            if (ctx.mounted) setState(() => progress = p);
                          });
                          if (!ctx.mounted) return;
                          if (path == null) {
                            setState(() {
                              busy = false;
                              failed = true;
                              message = 'Download failed. Try again.';
                            });
                            return;
                          }
                          final ok = await UpdateService.installApk(path);
                          if (!ctx.mounted) return;
                          if (!ok) {
                            setState(() {
                              busy = false;
                              failed = true;
                              message = 'Could not open the installer.';
                            });
                            return;
                          }
                          Navigator.of(ctx).pop();
                        },
                  child: const Text('Update'),
                )
              else if (canDesktopUpdate)
                FilledButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() {
                            busy = true;
                            failed = false;
                            message = null;
                            progress = 0;
                          });
                          final result = await UpdateService.stageDesktopUpdate(
                            info,
                            (p) {
                              if (ctx.mounted) setState(() => progress = p);
                            },
                          );
                          if (!ctx.mounted) return;
                          final staged = result.staged;
                          if (staged == null) {
                            setState(() {
                              busy = false;
                              failed = true;
                              message = result.error ?? 'Update failed.';
                            });
                            return;
                          }
                          final ok = await UpdateService.applyStagedUpdate(
                            staged,
                          );
                          if (!ctx.mounted) return;
                          if (!ok) {
                            setState(() {
                              busy = false;
                              failed = true;
                              message = 'Could not start the updater.';
                            });
                            return;
                          }
                          setState(
                            () =>
                                message = 'Restarting to finish the update...',
                          );
                          await Future<void>.delayed(
                            const Duration(milliseconds: 300),
                          );
                          await _quitForUpdate();
                        },
                  child: const Text('Update'),
                )
              else
                FilledButton(
                  onPressed: () async {
                    final uri = Uri.parse(updateReleasePage);
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      );
                    }
                    dismiss();
                  },
                  child: const Text('Open releases'),
                ),
            ],
          ),
        ),
      );
    },
  );
}
