import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../main.dart';

class YouScreen extends StatefulWidget {
  final DangoTheme theme;
  final ValueChanged<DangoTheme> onThemeChanged;
  final double uiScale;
  final ValueChanged<double> onUiScaleChanged;
  final bool matureConsent;
  final ValueChanged<bool> onMatureConsentChanged;
  const YouScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
    required this.uiScale,
    required this.onUiScaleChanged,
    required this.matureConsent,
    required this.onMatureConsentChanged,
  });
  @override
  State<YouScreen> createState() => _YouScreenState();
}

class _YouScreenState extends State<YouScreen> {
  int tab = 0;
  Profile? profile;
  List<Profile> profiles = const [];
  String? error;
  bool loading = true;
  bool busy = false;
  String msg = '';
  bool discordRpc = true;
  bool discordHideMature = true;
  String discordMasked = '';
  bool discordSaved = false;
  bool cwWatchlistOnly = false;
  bool ignoreAdultContent = true;
  AppContentType? _ignoreCt;
  bool lanHasPassword = false;
  List<Map<String, dynamic>> registries = const [];
  Map<String, dynamic> sync = const {};
  Map<String, dynamic> gh = const {};
  Map<String, dynamic> gUser = const {};
  Map<String, dynamic> gCfg = const {};
  Map<String, dynamic> gAuth = const {};
  Map<String, dynamic> offlineDb = const {};
  bool syncLoaded = false;
  String syncMsg = '';
  final nameCtrl = TextEditingController();
  final currentPwCtrl = TextEditingController();
  final newPwCtrl = TextEditingController();
  final newProfileNameCtrl = TextEditingController();
  final newProfilePwCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ct = AppContentScope.of(context).contentType;
    if (_ignoreCt != ct) {
      _ignoreCt = ct;
    }
    _loadContentSettings(ct);
  }

  Future<void> _loadContentSettings(AppContentType ct) async {
    final ignoreKey = switch (ct) {
      AppContentType.tv => 'tvIgnoreAdultContent',
      AppContentType.asmr => 'asmrIgnoreAdultContent',
      AppContentType.anime => 'ignoreAdultContent',
    };
    final listOnlyKey = switch (ct) {
      AppContentType.tv => 'tvCwWatchlistOnly',
      AppContentType.asmr => 'asmrCwWatchlistOnly',
      AppContentType.anime => 'cwWatchlistOnly',
    };
    final results = await Future.wait<dynamic>([
      DangoApi.I.getSetting(ignoreKey).catchError((_) => 'true'),
      DangoApi.I.getSetting(listOnlyKey).catchError((_) => 'false'),
    ]);
    if (!mounted) return;
    setState(() {
      ignoreAdultContent = _asBool(results[0], true);
      cwWatchlistOnly = _asBool(results[1], false);
    });
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    currentPwCtrl.dispose();
    newPwCtrl.dispose();
    newProfileNameCtrl.dispose();
    newProfilePwCtrl.dispose();
    super.dispose();
  }

  bool _asBool(dynamic v, bool fallback) {
    final s = v?.toString();
    if (s == 'true' || s == '1') return true;
    if (s == 'false' || s == '0') return false;
    return fallback;
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final p = await DangoApi.I.currentProfile();
      final owner = p?.owner == true;
      final ct = AppContentScope.of(context).contentType;
      final listOnlyKey = switch (ct) {
        AppContentType.tv => 'tvCwWatchlistOnly',
        AppContentType.asmr => 'asmrCwWatchlistOnly',
        AppContentType.anime => 'cwWatchlistOnly',
      };
      final ignoreKey = switch (ct) {
        AppContentType.tv => 'tvIgnoreAdultContent',
        AppContentType.asmr => 'asmrIgnoreAdultContent',
        AppContentType.anime => 'ignoreAdultContent',
      };
      final results = await Future.wait<dynamic>([
        DangoApi.I.appStatus().catchError((_) => <dynamic, dynamic>{}),
        DangoApi.I.getSetting('discordRPCEnabled').catchError((_) => 'true'),
        DangoApi.I.getSetting(listOnlyKey).catchError((_) => 'false'),
        owner
            ? DangoApi.I.profilesStatus().catchError((_) => const <Profile>[])
            : Future.value(p == null ? const <Profile>[] : [p]),
        owner
            ? DangoApi.I.discordGatewayStatus().catchError(
                (_) => <dynamic, dynamic>{},
              )
            : Future.value(<dynamic, dynamic>{}),
        owner
            ? DangoApi.I.providerRegistries().catchError(
                (_) => const <Map<String, dynamic>>[],
              )
            : Future.value(const <Map<String, dynamic>>[]),
        DangoApi.I.getPref('agreedToViewMature').catchError((_) => null),
        DangoApi.I.getSetting(ignoreKey).catchError((_) => 'true'),
        DangoApi.I.getSetting('discordRPCHideMature').catchError((_) => 'true'),
      ]);
      if (!mounted) return;
      final app = results[0] is Map ? results[0] as Map : const {};
      final gw = results[4] is Map ? results[4] as Map : const {};
      setState(() {
        profile = p;
        lanHasPassword = app['hasPassword'] == true;
        discordRpc = _asBool(results[1], true);
        cwWatchlistOnly = _asBool(results[2], false);
        ignoreAdultContent = _asBool(results[7], true);
        discordHideMature = _asBool(results[8], true);
        profiles = (results[3] as List).whereType<Profile>().toList();
        discordSaved = gw['hasToken'] == true;
        discordMasked = (gw['masked'] ?? '').toString();
        registries = (results[5] as List)
            .whereType<Map>()
            .map((r) => Map<String, dynamic>.from(r))
            .toList();
        nameCtrl.text = p?.name ?? '';
        loading = false;
      });
      if (syncLoaded || tab == 3) await _loadSync();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> _restart(String text) async {
    await DangoApi.I.appLogout().catchError((_) {});
    await DangoApi.I.profileLogout().catchError((_) {});
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('Restart required'),
        content: Text(text),
        actions: [
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              Navigator.of(context).pushAndRemoveUntil(
                MaterialPageRoute(
                  builder: (_) => RootScreen(
                    theme: widget.theme,
                    onThemeChanged: widget.onThemeChanged,
                    uiScale: widget.uiScale,
                    onUiScaleChanged: widget.onUiScaleChanged,
                    matureConsent: widget.matureConsent,
                    onMatureConsentChanged: widget.onMatureConsentChanged,
                  ),
                ),
                (_) => false,
              );
            },
            child: const Text('Restart now'),
          ),
        ],
      ),
    );
  }

  Widget _card(String title, Widget child) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );

  ImageProvider? _avatarImage(Profile? p) {
    final img = p?.image;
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

  Widget _avatar(Profile? p, {double radius = 28}) {
    final img = _avatarImage(p);
    final letter = (p?.name.isNotEmpty == true ? p!.name[0] : '?')
        .toUpperCase();
    return CircleAvatar(
      radius: radius,
      backgroundImage: img,
      child: img == null
          ? Text(letter, style: TextStyle(fontSize: radius * 0.75))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final owner = profile?.owner == true;
    final tabs = <(IconData, String)>[
      (Icons.person_outline, 'Profile'),
      (Icons.palette_outlined, 'Appearance'),
      (Icons.tune, 'Settings'),
      (Icons.sync, 'Sync & Data'),
      if (owner) (Icons.admin_panel_settings_outlined, 'Admin'),
    ];
    if (tab >= tabs.length) tab = 0;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              _avatar(profile),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile?.name ?? 'You',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      owner ? 'Owner' : 'Profile',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    if (error != null)
                      Text(error!, style: TextStyle(color: scheme.error)),
                    if (msg.isNotEmpty)
                      Text(msg, style: TextStyle(color: scheme.primary)),
                  ],
                ),
              ),
              IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
            ],
          ),
          const SizedBox(height: 12),
          if (loading) const LinearProgressIndicator(),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, c) {
              final compact = c.maxWidth < 430;
              return SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (var i = 0; i < tabs.length; i++)
                    ButtonSegment(
                      value: i,
                      tooltip: tabs[i].$2,
                      icon: compact ? null : Icon(tabs[i].$1),
                      label: compact
                          ? Icon(tabs[i].$1)
                          : Text(tabs[i].$2, overflow: TextOverflow.ellipsis),
                    ),
                ],
                selected: {tab},
                onSelectionChanged: (s) {
                  final t = s.first;
                  setState(() {
                    tab = t;
                    msg = '';
                  });
                  if (t == 3 && !syncLoaded) _loadSync();
                },
              );
            },
          ),
          const SizedBox(height: 16),
          if (tab == 0) ..._profileTab(owner),
          if (tab == 1) ..._appearanceTab(scheme),
          if (tab == 2) ..._settingsTab(owner),
          if (tab == 3) ..._syncTab(owner, scheme),
          if (owner && tab == 4) ..._adminTab(scheme),
        ],
      ),
    );
  }

  Future<void> _pickAvatar() async {
    try {
      final x = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 85,
      );
      if (x == null) return;
      final bytes = await x.readAsBytes();
      if (bytes.length > 2 * 1024 * 1024) {
        setState(() => msg = 'Image must be smaller than 2 MB');
        return;
      }
      final mime = switch (x.path.toLowerCase().split('.').last) {
        'png' => 'image/png',
        'webp' => 'image/webp',
        'gif' => 'image/gif',
        _ => 'image/jpeg',
      };
      setState(() {
        busy = true;
        msg = '';
      });
      await DangoApi.I.profileUpdate(
        avatar: 'data:$mime;base64,${base64Encode(bytes)}',
      );
      await _load();
      setState(() => msg = 'Avatar updated');
    } catch (e) {
      setState(() => msg = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<Widget> _profileTab(bool owner) => [
    _card(
      'Profile',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _avatar(profile, radius: 32),
              const SizedBox(width: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: busy ? null : _pickAvatar,
                    child: const Text('Upload image'),
                  ),
                  if (profile?.image?.startsWith('/api/profiles/avatar/') ==
                          true ||
                      profile?.image?.startsWith('data:') == true)
                    OutlinedButton(
                      onPressed: busy
                          ? null
                          : () async {
                              setState(() {
                                busy = true;
                                msg = '';
                              });
                              try {
                                await DangoApi.I.profileUpdate(avatar: null);
                                await _load();
                                setState(() => msg = 'Avatar cleared');
                              } catch (e) {
                                setState(() => msg = '$e');
                              } finally {
                                if (mounted) setState(() => busy = false);
                              }
                            },
                      child: const Text('Clear'),
                    ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Uploaded image > sync account image > default.',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: nameCtrl,
            decoration: const InputDecoration(
              labelText: 'Profile name',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: busy
                ? null
                : () async {
                    setState(() {
                      busy = true;
                      msg = '';
                    });
                    try {
                      await DangoApi.I.profileUpdate(
                        name: nameCtrl.text.trim(),
                      );
                      await _load();
                      setState(() => msg = 'Name saved');
                    } catch (e) {
                      setState(() => msg = '$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: const Text('Save name'),
          ),
        ],
      ),
    ),
    _card(
      profile?.protected == true ? 'Change password' : 'Set password',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (profile?.protected == true) ...[
            TextField(
              controller: currentPwCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Current password',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
          ],
          TextField(
            controller: newPwCtrl,
            obscureText: true,
            decoration: InputDecoration(
              labelText: profile?.protected == true
                  ? 'New password (empty clears)'
                  : 'Password (optional, min 8)',
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton.tonal(
            onPressed: busy
                ? null
                : () async {
                    setState(() {
                      busy = true;
                      msg = '';
                    });
                    try {
                      await DangoApi.I.profileUpdate(
                        currentPassword: currentPwCtrl.text,
                        password: newPwCtrl.text,
                      );
                      if (!mounted) return;
                      currentPwCtrl.clear();
                      newPwCtrl.clear();
                      await _restart(
                        'Profile password changed. Restart app to re-authenticate safely.',
                      );
                    } catch (e) {
                      setState(() => msg = '$e');
                    } finally {
                      if (mounted) setState(() => busy = false);
                    }
                  },
            child: const Text('Save password'),
          ),
        ],
      ),
    ),
    _card(
      'Session',
      FilledButton.tonal(
        onPressed: busy
            ? null
            : () async {
                await DangoApi.I.profileLogout().catchError((_) {});
                if (mounted) {
                  await _restart(
                    'Signed out. Restarting to profile selection.',
                  );
                }
              },
        child: const Text('Switch profile / sign out'),
      ),
    ),
    if (owner)
      _card(
        'Add profile',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              profile?.protected == true
                  ? 'New profiles start empty. No password means anyone passing LAN lock can enter.'
                  : 'Protect owner profile first before adding profiles.',
            ),
            const SizedBox(height: 8),
            TextField(
              controller: newProfileNameCtrl,
              decoration: const InputDecoration(
                labelText: 'Name',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: newProfilePwCtrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'Password (optional, min 8)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: busy || profile?.protected != true
                  ? null
                  : () async {
                      setState(() {
                        busy = true;
                        msg = '';
                      });
                      try {
                        await DangoApi.I.profileCreate(
                          newProfileNameCtrl.text.trim(),
                          newProfilePwCtrl.text,
                        );
                        newProfileNameCtrl.clear();
                        newProfilePwCtrl.clear();
                        await _load();
                        setState(() => msg = 'Profile created');
                      } catch (e) {
                        setState(() => msg = '$e');
                      } finally {
                        if (mounted) setState(() => busy = false);
                      }
                    },
              child: const Text('Create profile'),
            ),
          ],
        ),
      ),
    if (owner && profiles.where((p) => !p.owner).isNotEmpty)
      _card(
        'Other profiles',
        Column(
          children: [
            for (final p in profiles.where((p) => !p.owner))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _avatar(p, radius: 20),
                title: Text(p.name),
                subtitle: Text(
                  p.protected ? 'Password protected' : 'No password',
                ),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    TextButton(
                      onPressed: () => _resetProfilePassword(p),
                      child: const Text('Password'),
                    ),
                    TextButton(
                      onPressed: () => _deleteProfile(p),
                      child: Text(
                        'Delete',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
  ];

  Future<void> _setMatureConsent(bool v) async {
    if (!v) {
      widget.onMatureConsentChanged(false);
      await DangoApi.I.setPref('agreedToViewMature', 'false');
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Content Warning'),
        content: const Text(
          'This section contains mature content intended for adult audiences.\n\n'
          'By proceeding, you confirm that you are 18 years of age or older '
          '(or the age of majority in your jurisdiction) and wish to view this content.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Go Back'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text("I'm 18+, Continue"),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    widget.onMatureConsentChanged(true);
    await DangoApi.I.setPref('agreedToViewMature', 'true');
  }

  List<Widget> _appearanceTab(ColorScheme scheme) => [
    _card(
      'Palette',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Taro is the default. Pick a palette that suits you.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final t in DangoTheme.values)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => widget.onThemeChanged(t),
                  child: Container(
                    width: 160,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: t == widget.theme
                          ? scheme.secondaryContainer
                          : scheme.surfaceContainer,
                      border: Border.all(
                        color: t == widget.theme
                            ? scheme.primary
                            : scheme.outline,
                        width: t == widget.theme ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: t.swatch,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.black45),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                t.label,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                t.blurb,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (t == widget.theme)
                          Icon(Icons.check, color: scheme.primary, size: 18),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    ),
    _card(
      'Display scale',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Adjust UI zoom if things feel too zoomed out.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          Slider(
            value: widget.uiScale.clamp(1.0, 3.0),
            min: 1.0,
            max: 3.0,
            divisions: 40,
            label: '${(widget.uiScale * 100).round()}%',
            onChanged: widget.onUiScaleChanged,
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('100%', style: TextStyle(color: scheme.onSurfaceVariant)),
              Text(
                '${(widget.uiScale * 100).round()}%',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              Text('300%', style: TextStyle(color: scheme.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    ),
    _card(
      'Content',
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Allow mature content'),
        subtitle: const Text(
          'Shows 18+ section in navigation. You can reset this anytime.',
        ),
        value: widget.matureConsent,
        onChanged: _setMatureConsent,
      ),
    ),
  ];

  Future<void> _setIgnoreAdult(
    bool v, {
    String listNoun = 'watchlist',
    String continueNoun = 'continue watching',
  }) async {
    final contentType = AppContentScope.of(context).contentType;
    final settingKey = switch (contentType) {
      AppContentType.tv => 'tvIgnoreAdultContent',
      AppContentType.asmr => 'asmrIgnoreAdultContent',
      AppContentType.anime => 'ignoreAdultContent',
    };
    if (v) {
      setState(() => ignoreAdultContent = true);
      await DangoApi.I.setSetting(settingKey, 'true');
      return;
    }
    var purgeCount = 0;
    try {
      if (contentType == AppContentType.tv) {
        purgeCount = await DangoApi.I.tvProgressAdultCount();
      } else if (contentType == AppContentType.asmr) {
        purgeCount = await DangoApi.I.asmrProgressAdultCount();
      } else {
        purgeCount = await DangoApi.I.continueWatchingAdultCount(
          contentType: 'anime',
        );
      }
    } catch (_) {}
    if (!mounted) return;
    if (purgeCount > 0) {
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Show adult entries?'),
          content: Text(
            '$purgeCount adult ${purgeCount == 1 ? 'entry' : 'entries'} not in your $listNoun '
            '${purgeCount == 1 ? 'is' : 'are'} currently hidden from $continueNoun. '
            'You can purge ${purgeCount == 1 ? 'it' : 'them'} from the database instead of showing ${purgeCount == 1 ? 'it' : 'them'}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop('show'),
              child: const Text('Show them'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop('purge'),
              child: Text('Purge $purgeCount'),
            ),
          ],
        ),
      );
      if (action == 'purge') {
        try {
          if (contentType == AppContentType.tv) {
            await DangoApi.I.tvProgressPurgeAdult();
          } else if (contentType == AppContentType.asmr) {
            await DangoApi.I.asmrProgressPurgeAdult();
          } else {
            await DangoApi.I.continueWatchingPurgeAdult(contentType: 'anime');
          }
        } catch (_) {}
      } else if (action != 'show') {
        return;
      }
    }
    if (!mounted) return;
    setState(() => ignoreAdultContent = false);
    await DangoApi.I.setSetting(settingKey, 'false');
  }

  List<Widget> _settingsTab(bool owner) {
    final ct = AppContentScope.of(context).contentType;
    final listLabel = switch (ct) {
      AppContentType.tv => 'TV Watchlist',
      AppContentType.asmr => 'Listening List',
      _ => 'Watchlist',
    };
    final continueLabel = switch (ct) {
      AppContentType.asmr => 'Continue Listening',
      _ => 'Continue Watching',
    };
    final listNoun = switch (ct) {
      AppContentType.tv => 'TV watchlist',
      AppContentType.asmr => 'listening list',
      _ => 'watchlist',
    };
    final continueNoun = switch (ct) {
      AppContentType.asmr => 'continue listening',
      _ => 'continue watching',
    };
    return [
      _card(
        listLabel,
        Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Only show $continueLabel for items in $listNoun'),
              subtitle: const Text('Off by default.'),
              value: cwWatchlistOnly,
              onChanged: (v) async {
                setState(() => cwWatchlistOnly = v);
                final key = switch (ct) {
                  AppContentType.tv => 'tvCwWatchlistOnly',
                  AppContentType.asmr => 'asmrCwWatchlistOnly',
                  AppContentType.anime => 'cwWatchlistOnly',
                };
                await DangoApi.I.setSetting(key, '$v');
              },
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Hide adult content from $continueNoun'),
              subtitle: const Text('On by default.'),
              value: ignoreAdultContent,
              onChanged: (v) => _setIgnoreAdult(
                v,
                listNoun: listNoun,
                continueNoun: continueNoun,
              ),
            ),
          ],
        ),
      ),
      if (owner)
        _card(
          'Discord Presence',
          Column(
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Discord Rich Presence'),
                subtitle: const Text('Enabled by default.'),
                value: discordRpc,
                onChanged: (v) async {
                  setState(() => discordRpc = v);
                  await DangoApi.I.setSetting('discordRPCEnabled', '$v');
                },
              ),
              if (discordRpc)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Hide mature content'),
                  subtitle: const Text(
                    'Hide mature content (18+) from Discord Rich Presence.',
                  ),
                  value: discordHideMature,
                  onChanged: (v) async {
                    setState(() => discordHideMature = v);
                    await DangoApi.I.setSetting('discordRPCHideMature', '$v');
                  },
                ),
              const Divider(height: 1),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Discord Mobile Presence (Gateway)'),
                subtitle: Text(
                  discordSaved
                      ? 'Token saved ($discordMasked)'
                      : 'No token saved',
                ),
                trailing: FilledButton.tonal(
                  onPressed: _editDiscordToken,
                  child: const Text('Configure'),
                ),
              ),
            ],
          ),
        ),
      _card(
        'About',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.info_outline),
              title: const Text('dango'),
              subtitle: const Text('Version 1.0.0'),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.code),
              title: const Text('Source'),
              subtitle: const Text('github.com/serifpersia/dango'),
              onTap: () => launchUrl(
                Uri.parse('https://github.com/serifpersia/dango'),
                mode: LaunchMode.externalApplication,
              ),
            ),
          ],
        ),
      ),
    ];
  }

  Future<void> _loadSync() async {
    try {
      final results = await Future.wait<dynamic>([
        DangoApi.I.syncSettings().catchError((_) => <String, dynamic>{}),
        DangoApi.I.githubStatus().catchError((_) => <String, dynamic>{}),
        DangoApi.I.googleUser().catchError((_) => <String, dynamic>{}),
        DangoApi.I.googleConfigStatus().catchError((_) => <String, dynamic>{}),
        DangoApi.I.googleAuthInfo().catchError((_) => <String, dynamic>{}),
        DangoApi.I.offlineDbInfo().catchError((_) => <String, dynamic>{}),
      ]);
      if (!mounted) return;
      setState(() {
        sync = Map<String, dynamic>.from(results[0] as Map);
        gh = Map<String, dynamic>.from(results[1] as Map);
        gUser = Map<String, dynamic>.from(results[2] as Map);
        gCfg = Map<String, dynamic>.from(results[3] as Map);
        gAuth = Map<String, dynamic>.from(results[4] as Map);
        offlineDb = Map<String, dynamic>.from(results[5] as Map);
        syncLoaded = true;
      });
      await _refreshProfileHeader();
    } catch (e) {
      if (mounted) {
        setState(() {
          syncMsg = '$e';
          syncLoaded = true;
        });
      }
    }
  }

  Future<void> _refreshProfileHeader() async {
    final p = await DangoApi.I.currentProfile().catchError((_) => null);
    if (!mounted || p == null) return;
    setState(() {
      profile = p;
      nameCtrl.text = p.name;
    });
  }

  List<Widget> _syncTab(bool owner, ColorScheme scheme) {
    final auth = (sync['authenticatedProviders'] as Map?) ?? const {};
    final opts = <String, String>{
      'default': 'Default (Priority Based)',
      if (auth['github'] == true) 'github': 'GitHub',
      if (auth['google'] == true) 'google': 'Google Drive',
      'none': 'None (Local Only)',
    };
    final actual = (sync['actualActiveProvider'] ?? 'none').toString();
    final sel = (sync['activeProvider'] ?? 'default').toString();
    final ghUser = gh['user'] is Map
        ? Map<String, dynamic>.from(gh['user'] as Map)
        : null;
    final ghDev = gh['device'] is Map
        ? Map<String, dynamic>.from(gh['device'] as Map)
        : const {};
    final ghVer = ghDev['verification'] is Map
        ? Map<String, dynamic>.from(ghDev['verification'] as Map)
        : null;
    final gEmail = (gUser['email'] ?? '').toString();
    final gName = (gUser['name'] ?? '').toString();
    final offlineStats = offlineDb['stats'] is Map
        ? Map<String, dynamic>.from(offlineDb['stats'] as Map)
        : const {};
    return [
      if (!syncLoaded) const LinearProgressIndicator(),
      if (syncMsg.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(syncMsg, style: TextStyle(color: scheme.primary)),
        ),
      _card(
        'Active Sync Provider',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Choose sync provider. Default uses first available logged-in provider.',
                  ),
                ),
                IconButton(
                  tooltip: 'Check sync status',
                  onPressed: () async {
                    await _loadSync();
                    setState(() => syncMsg = 'Sync status refreshed');
                  },
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Current: ${actual == 'none'
                  ? 'Local Only (No Sync)'
                  : actual == 'google'
                  ? 'Google Drive'
                  : actual == 'github'
                  ? 'GitHub'
                  : actual}',
              style: TextStyle(
                color: scheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: opts.containsKey(sel) ? sel : 'default',
              items: [
                for (final e in opts.entries)
                  DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) async {
                if (v == null) return;
                await DangoApi.I.saveSyncProvider(v);
                await _loadSync();
                setState(() => syncMsg = 'Sync provider updated');
              },
            ),
          ],
        ),
      ),
      _card(
        'GitHub Cloud Sync',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Sync local data through private GitHub repo dango-sync-data.',
            ),
            const SizedBox(height: 8),
            if (gh['authenticated'] == true && ghUser != null) ...[
              Text(
                'Signed in as: ${(ghUser['name'] ?? ghUser['login'] ?? '').toString()}',
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  await DangoApi.I.githubLogout();
                  await _loadSync();
                  setState(
                    () => syncMsg = 'GitHub signed out. Restart app if sync state looks stale.',
                  );
                },
                child: const Text('Sign Out'),
              ),
            ] else ...[
              FilledButton.tonal(
                onPressed: () async {
                  final d = await DangoApi.I.githubStart();
                  setState(() => gh = {...gh, 'device': d});
                  final uri =
                      ((d['verification'] as Map?)?['verification_uri'] ?? '')
                          .toString();
                  if (uri.isNotEmpty) {
                    try {
                      await launchUrl(
                        Uri.parse(uri),
                        mode: LaunchMode.externalApplication,
                      );
                    } catch (_) {
                      if (mounted) {
                        setState(
                          () => syncMsg = 'Open this URL to verify: $uri',
                        );
                      }
                    }
                  }
                  await _pollGithub();
                },
                child: Text(
                  ghDev['status'] == 'pending'
                      ? 'Waiting for GitHub...'
                      : 'Sign in with GitHub',
                ),
              ),
              if (ghDev['status'] == 'pending' && ghVer != null) ...[
                const SizedBox(height: 8),
                SelectableText(
                  'Code: ${(ghVer['user_code'] ?? '').toString()}',
                ),
                TextButton(
                  onPressed: () => launchUrl(
                    Uri.parse((ghVer['verification_uri'] ?? '').toString()),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: const Text('Open GitHub verification'),
                ),
              ],
              if (ghDev['status'] == 'error')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    (ghDev['error'] ?? 'GitHub auth failed').toString(),
                    style: TextStyle(color: scheme.error),
                  ),
                ),
              if (gh['authenticated'] != true)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(
                    onPressed: () async {
                      await _loadSync();
                      setState(
                        () => syncMsg = gh['authenticated'] == true
                            ? 'GitHub sign-in detected.'
                            : 'No GitHub sign-in detected yet.',
                      );
                    },
                    child: const Text('I signed in - Check status'),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            _inlineAuthField(
              'GitHub Client ID override',
              gh['hasCustomClientId'] == true,
              (v) => DangoApi.I.saveGithubAuth(v),
            ),
          ],
        ),
      ),
      _card(
        'Google Drive Sync',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sign in with Google account to enable synchronization.'),
            const SizedBox(height: 8),
            if (gEmail.isNotEmpty) ...[
              Text('Signed in as: $gName ($gEmail)'),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  await DangoApi.I.googleLogout();
                  await _loadSync();
                  setState(
                    () => syncMsg = 'Google signed out. Restart app if sync state looks stale.',
                  );
                },
                child: const Text('Sign Out'),
              ),
            ] else ...[
              FilledButton.tonal(
                onPressed: gCfg['hasConfig'] == true
                    ? () async {
                        final r = await DangoApi.I.googleLogin();
                        final url = (r['url'] ?? '').toString();
                        if (url.isNotEmpty) {
                          try {
                            await launchUrl(
                              Uri.parse(url),
                              mode: LaunchMode.externalApplication,
                            );
                            setState(
                              () => syncMsg = 'Opened Google sign-in in browser. Complete it, then restart app.',
                            );
                          } catch (_) {
                            setState(
                              () => syncMsg = 'Open this URL to sign in: $url',
                            );
                          }
                        } else {
                          await _loadSync();
                          setState(
                            () => syncMsg = 'Google sync active. Restart app if UI looks stale.',
                          );
                        }
                      }
                    : null,
                child: const Text('Sign in with Google'),
              ),
              if (gCfg['hasConfig'] != true)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Google sync is not configured on the server.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              if (gEmail.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: OutlinedButton(
                    onPressed: () async {
                      await _loadSync();
                      setState(
                        () => syncMsg =
                            gUser['email'] != null &&
                                gUser['email'].toString().isNotEmpty
                            ? 'Google sign-in detected.'
                            : 'No Google sign-in detected yet.',
                      );
                    },
                    child: const Text('I signed in - Check status'),
                  ),
                ),
            ],
            const SizedBox(height: 8),
            _googleOverrideFields(),
          ],
        ),
      ),
      _card(
        'Database Management',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Backup/restore all databases (anime, manga, TV, ASMR). Legacy anime .db restore supported.',
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: _backupDb,
                  child: const Text('Backup Database'),
                ),
                OutlinedButton(
                  onPressed: _restoreDb,
                  child: const Text('Restore Database'),
                ),
              ],
            ),
          ],
        ),
      ),
      if (owner)
        _card(
          'Offline Database',
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                offlineDb['exists'] == true
                    ? 'Offline DB ready'
                    : 'Offline DB missing',
              ),
              if ((offlineDb['lastUpdated'] ?? '').toString().isNotEmpty)
                Text('Last update: ${offlineDb['lastUpdated']}'),
              if ((offlineDb['error'] ?? '').toString().isNotEmpty)
                Text(
                  'Error: ${offlineDb['error']}',
                  style: TextStyle(color: scheme.error),
                ),
              if (offlineStats.isNotEmpty)
                Text(
                  'Anime: ${offlineStats['anime'] ?? 0}, Manga: ${offlineStats['manga'] ?? 0}, TV: ${offlineStats['tv'] ?? 0}',
                ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Auto-check updates'),
                value: offlineDb['autoUpdateEnabled'] == true,
                onChanged: (v) async {
                  await DangoApi.I.setOfflineDbAutoUpdate(v);
                  await _loadSync();
                },
              ),
              FilledButton.tonal(
                onPressed: offlineDb['isRefreshing'] == true
                    ? null
                    : () async {
                        await DangoApi.I.triggerOfflineDbUpdate();
                        await _loadSync();
                        setState(() => syncMsg = 'Offline DB refresh started');
                      },
                child: Text(
                  offlineDb['isRefreshing'] == true
                      ? 'Refreshing...'
                      : 'Refresh Offline DB',
                ),
              ),
            ],
          ),
        ),
    ];
  }

  Future<void> _pollGithub() async {
    for (var i = 0; i < 60; i++) {
      await Future<void>.delayed(const Duration(seconds: 5));
      final d = await DangoApi.I.githubPoll().catchError(
        (_) => <String, dynamic>{'status': 'error', 'error': 'poll failed'},
      );
      if (!mounted) return;
      setState(() => gh = {...gh, 'device': d});
      if (d['status'] == 'success') {
        await _loadSync();
        setState(
          () => syncMsg =
              'GitHub connected. Restart app if sync state looks stale.',
        );
        return;
      }
      if (d['status'] == 'error') {
        setState(
          () => syncMsg = (d['error'] ?? 'GitHub auth failed').toString(),
        );
        return;
      }
    }
  }

  Widget _inlineAuthField(
    String label,
    bool active,
    Future<void> Function(String v) save,
  ) {
    final c = TextEditingController();
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        'Advanced: use your own auth ${active ? "(override active)" : ""}',
        style: const TextStyle(fontSize: 13),
      ),
      children: [
        TextField(
          controller: c,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: () async {
                await save(c.text.trim());
                await _loadSync();
                setState(() => syncMsg = 'Saved');
              },
              child: const Text('Save'),
            ),
            OutlinedButton(
              onPressed: () async {
                await save('');
                await _loadSync();
                setState(() => syncMsg = 'Cleared');
              },
              child: const Text('Use defaults'),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Widget _googleOverrideFields() {
    final w = TextEditingController();
    final id = TextEditingController();
    final sec = TextEditingController();
    final active =
        gAuth['hasCustomWorkerUrl'] == true ||
        gAuth['hasCustomClientId'] == true ||
        gAuth['hasClientSecret'] == true;
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(
        'Advanced: use your own auth ${active ? "(override active)" : ""}',
        style: const TextStyle(fontSize: 13),
      ),
      children: [
        TextField(
          controller: w,
          decoration: const InputDecoration(
            labelText: 'Worker URL (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: id,
          decoration: const InputDecoration(
            labelText: 'Client ID (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: sec,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'Client Secret (optional)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: () async {
                await DangoApi.I.saveGoogleAuth(
                  workerUrl: w.text.trim(),
                  clientId: id.text.trim(),
                  clientSecret: sec.text.trim(),
                );
                await _loadSync();
                setState(() => syncMsg = 'Saved');
              },
              child: const Text('Save override'),
            ),
            OutlinedButton(
              onPressed: () async {
                await DangoApi.I.saveGoogleAuth(
                  workerUrl: '',
                  clientId: '',
                  clientSecret: '',
                );
                await _loadSync();
                setState(() => syncMsg = 'Cleared');
              },
              child: const Text('Use defaults'),
            ),
          ],
        ),
        const SizedBox(height: 8),
      ],
    );
  }

  Future<void> _backupDb() async {
    try {
      final bytes = await DangoApi.I.backupDbBytes();
      final dir =
          await getDownloadsDirectory() ??
          await getApplicationDocumentsDirectory();
      final file = File(
        '${dir.path}${Platform.pathSeparator}dango-backup.json',
      );
      await file.writeAsBytes(bytes);
      setState(() => syncMsg = 'Backup saved: ${file.path}');
    } catch (e) {
      setState(() => syncMsg = '$e');
    }
  }

  Future<void> _restoreDb() async {
    final ctrl = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Restore Database'),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Backup file path (.json/.db)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    if (path == null || path.isEmpty) return;
    try {
      final bytes = await File(path).readAsBytes();
      final name = path.split(RegExp(r'[\\\/]+')).last;
      final res = await DangoApi.I.restoreDbBytes(bytes, name);
      if (!mounted) return;
      setState(
        () => syncMsg =
            'Restore ok: ${res['restored'] ?? res['imported'] ?? 'done'}',
      );
      await _restart('Database restored. Restart app to load fresh data.');
    } catch (e) {
      setState(() => syncMsg = '$e');
    }
  }

  List<Widget> _adminTab(ColorScheme scheme) => [
    _card(
      'LAN Lock',
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(lanHasPassword ? 'Password set' : 'No password set'),
        subtitle: const Text(
          'Require password for this server on LAN/devices.',
        ),
        trailing: Wrap(
          spacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _editLanPassword,
              child: Text(lanHasPassword ? 'Update' : 'Set'),
            ),
            if (lanHasPassword)
              OutlinedButton(
                onPressed: _removeLanPassword,
                child: const Text('Remove'),
              ),
          ],
        ),
      ),
    ),
    _card(
      'Provider Registries',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Higher entries win on ID collision.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          for (final r in registries.take(4))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text((r['name'] ?? r['id'] ?? '').toString()),
                        Text(
                          (r['url'] ?? '').toString(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch(
                    value: r['enabled'] == true,
                    onChanged: r['locked'] == true
                        ? null
                        : (v) async {
                            final next = registries
                                .map(
                                  (x) =>
                                      x['id'].toString() == r['id'].toString()
                                      ? {...x, 'enabled': v}
                                      : x,
                                )
                                .toList();
                            await DangoApi.I.setProviderRegistries(next);
                            await DangoApi.I.refreshProviders();
                            _load();
                          },
                  ),
                ],
              ),
            ),
          OutlinedButton.icon(
            onPressed: _editRegistries,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit registries'),
          ),
        ],
      ),
    ),
    _card(
      'Danger Zone',
      ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Clear Library Data'),
        subtitle: const Text(
          'Deletes watchlist/progress/queue/library rows. Settings/sync/offline cache kept.',
        ),
        trailing: FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _clearLibrary,
          child: const Text('Clear'),
        ),
      ),
    ),
  ];

  Future<void> _resetProfilePassword(Profile p) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset password: ${p.name}'),
        content: TextField(
          controller: ctrl,
          obscureText: true,
          decoration: const InputDecoration(
            labelText: 'New password (empty removes)',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await DangoApi.I.profileResetPassword(p.id, ctrl.text);
      await _load();
      setState(() => msg = 'Password updated');
    } catch (e) {
      setState(() => msg = '$e');
    }
  }

  Future<void> _deleteProfile(Profile p) async {
    var ack = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('Delete ${p.name}?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Signs them out now; local data removed on restart. Cloud backups/tracker lists stay.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: ack,
                onChanged: (v) => setD(() => ack = v == true),
                title: const Text('I understand'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              onPressed: ack ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Delete'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    try {
      await DangoApi.I.profileDelete(p.id);
      await _load();
      setState(() => msg = 'Profile deleted');
    } catch (e) {
      setState(() => msg = '$e');
    }
  }

  Future<void> _editDiscordToken() async {
    final ctrl = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discord Mobile Presence (Gateway)'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Use at your own risk. This uses Discord Gateway user token and violates Discord ToS. Discord may take action against your account. Only use if you understand and accept the risks.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Discord token',
                  border: OutlineInputBorder(),
                ),
              ),
              if (discordSaved)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Current: $discordMasked',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
        actions: [
          if (discordSaved)
            TextButton(
              onPressed: () async {
                await DangoApi.I.discordGatewayRemove();
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('Remove'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              try {
                final masked = await DangoApi.I.discordGatewaySave(
                  ctrl.text.trim(),
                );
                discordMasked = masked;
                discordSaved = true;
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text('$e')));
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true && mounted) _load();
  }

  Future<void> _editLanPassword() async {
    final pass = TextEditingController();
    final confirm = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          lanHasPassword ? 'Update LAN Password' : 'Set LAN Password',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: pass,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: confirm,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Confirm password'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () async {
              if (pass.text != confirm.text || pass.text.length < 4) {
                ScaffoldMessenger.of(ctx).showSnackBar(
                  const SnackBar(
                    content: Text('Passwords must match and be >= 4 chars'),
                  ),
                );
                return;
              }
              try {
                await DangoApi.I.appSetup(pass.text);
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx)
                      .showSnackBar(SnackBar(content: Text('$e')));
                }
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await _restart(
        'LAN Lock changed. Restart app to apply and re-authenticate.',
      );
    }
  }

  Future<void> _removeLanPassword() async {
    try {
      await DangoApi.I.appSetup('');
      if (mounted) await _restart('LAN Lock removed. Restart app to apply.');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }

  Future<void> _editRegistries() async {
    final rows = registries.map((r) => Map<String, dynamic>.from(r)).toList();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Provider Registries'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          Switch(
                            value: rows[i]['enabled'] == true,
                            onChanged: rows[i]['locked'] == true
                                ? null
                                : (v) => setD(() => rows[i]['enabled'] = v),
                          ),
                          SizedBox(
                            width: 180,
                            child: TextFormField(
                              initialValue: (rows[i]['name'] ?? '').toString(),
                              decoration: const InputDecoration(
                                labelText: 'Name',
                                isDense: true,
                              ),
                              enabled:
                                  rows[i]['locked'] != true &&
                                  rows[i]['builtin'] != true,
                              onChanged: (v) => rows[i]['name'] = v,
                            ),
                          ),
                          SizedBox(
                            width: 260,
                            child: TextFormField(
                              initialValue: (rows[i]['url'] ?? '').toString(),
                              decoration: const InputDecoration(
                                labelText: 'URL/path',
                                isDense: true,
                              ),
                              enabled: rows[i]['locked'] != true,
                              onChanged: (v) => rows[i]['url'] = v,
                            ),
                          ),
                          if (rows[i]['builtin'] != true &&
                              rows[i]['locked'] != true)
                            IconButton(
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () => setD(() => rows.removeAt(i)),
                            ),
                        ],
                      ),
                    ),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => setD(
                        () => rows.add({
                          'id':
                              'custom-${DateTime.now().millisecondsSinceEpoch}',
                          'name': '',
                          'url': '',
                          'enabled': true,
                          'builtin': false,
                          'locked': false,
                        }),
                      ),
                      child: const Text('+ Add Registry'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                try {
                  await DangoApi.I.setProviderRegistries(rows);
                  await DangoApi.I.refreshProviders();
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx)
                        .showSnackBar(SnackBar(content: Text('$e')));
                  }
                }
              },
              child: const Text('Save & Refresh'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() => msg = 'Registries saved');
      _load();
    }
  }

  Future<void> _clearLibrary() async {
    var ack = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('Clear library data?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Permanently deletes watchlist/progress/queue/library rows. Settings/sync/offline cache kept.',
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: ack,
                onChanged: (v) => setD(() => ack = v == true),
                title: const Text('I understand'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                foregroundColor: Theme.of(ctx).colorScheme.onError,
              ),
              onPressed: ack ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Yes, delete everything'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) {
      try {
        await DangoApi.I.clearLibraryDatabase();
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(const SnackBar(content: Text('Library cleared')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text('$e')));
        }
      }
    }
  }
}
