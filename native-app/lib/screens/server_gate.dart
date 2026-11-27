import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';

class LanGateScreen extends StatefulWidget {
  final VoidCallback onUnlocked;

  const LanGateScreen({super.key, required this.onUnlocked});

  @override
  State<LanGateScreen> createState() => _LanGateScreenState();
}

class _LanGateScreenState extends State<LanGateScreen> {
  final controller = TextEditingController();
  String? error;
  bool busy = false;

  Future<void> _unlock() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await DangoApi.I.appLogin(controller.text);
      if (!mounted) return;
      widget.onUnlocked();
    } catch (e) {
      setState(() {
        error = e is ApiException ? e.message : 'Login failed';
        busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 16),
              Text(
                'This server is locked',
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: controller,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'App password',
                  border: OutlineInputBorder(),
                ),
                onSubmitted: (_) => _unlock(),
              ),
              if (error != null) ...[
                const SizedBox(height: 12),
                Text(error!, style: const TextStyle(color: Colors.red)),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy ? null : _unlock,
                child: Text(busy ? 'Checking…' : 'Unlock'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class ProfileGateScreen extends StatefulWidget {
  final VoidCallback onDone;

  const ProfileGateScreen({super.key, required this.onDone});

  @override
  State<ProfileGateScreen> createState() => _ProfileGateScreenState();
}

class _ProfileGateScreenState extends State<ProfileGateScreen> {
  List<Profile>? profiles;
  String? error;
  Profile? pending;
  final passwordCtrl = TextEditingController();
  bool busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final list = await DangoApi.I.profilesStatus();
      final unprotected = list.where((p) => !p.protected).toList();
      if (unprotected.length == 1 && list.length == 1) {
        await DangoApi.I.profileLogin(unprotected.first.id, '');
        if (!mounted) return;
        widget.onDone();
        return;
      }
      setState(() => profiles = list);
    } catch (e) {
      setState(() => error = 'Could not load profiles');
    }
  }

  Future<void> _login(Profile p) async {
    if (p.protected) {
      setState(() => pending = p);
      return;
    }
    await _submit(p, '');
  }

  Future<void> _submit(Profile p, String password) async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await DangoApi.I.profileLogin(p.id, password);
      if (!mounted) return;
      widget.onDone();
    } catch (e) {
      setState(() {
        error = e is ApiException ? e.message : 'Login failed';
        busy = false;
      });
    }
  }

  ImageProvider? _img(Profile p) {
    final img = p.image;
    if (img == null || img.isEmpty) return null;
    if (img.startsWith('data:')) {
      final i = img.indexOf(',');
      if (i > 0) return MemoryImage(base64Decode(img.substring(i + 1)));
    }
    if (img.startsWith('http://') || img.startsWith('https://')) {
      return NetworkImage(img);
    }
    if (img.startsWith('/')) return NetworkImage('${DangoApi.I.baseUrl}$img');
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = pending;
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: p != null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Enter password for "${p.name}"',
                        style: Theme.of(context).textTheme.titleMedium,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 16),
                      TextField(
                        controller: passwordCtrl,
                        obscureText: true,
                        autofocus: true,
                        decoration: const InputDecoration(
                          labelText: 'Password',
                          border: OutlineInputBorder(),
                        ),
                        onSubmitted: (_) => _submit(p, passwordCtrl.text),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Text(error!, style: const TextStyle(color: Colors.red)),
                      ],
                      const SizedBox(height: 16),
                      FilledButton(
                        onPressed: busy
                            ? null
                            : () => _submit(p, passwordCtrl.text),
                        child: const Text('Continue'),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          pending = null;
                          error = null;
                        }),
                        child: const Text('Back'),
                      ),
                    ],
                  )
                : profiles == null
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (error != null) Text(error!),
                      const CircularProgressIndicator(),
                    ],
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Choose a profile',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.center,
                        children: [
                          for (final profile in profiles!)
                            InkWell(
                              onTap: () => _login(profile),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                width: 110,
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  border: Border.all(color: Colors.white24),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Column(
                                  children: [
                                    () {
                                      final img = _img(profile);
                                      return CircleAvatar(
                                        radius: 28,
                                        backgroundImage: img,
                                        child: img == null
                                            ? Text(
                                                profile.name.isNotEmpty
                                                    ? profile.name[0]
                                                          .toUpperCase()
                                                    : '?',
                                                style: const TextStyle(
                                                  fontSize: 22,
                                                ),
                                              )
                                            : null,
                                      );
                                    }(),
                                    const SizedBox(height: 8),
                                    Text(
                                      profile.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
