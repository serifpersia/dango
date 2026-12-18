import 'dart:convert';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/app_scope.dart';
import '../core/breakpoints.dart';
import '../core/models.dart';
import '../core/theme.dart';
import '../core/ui_mode.dart';
import '../core/update_service.dart';
import '../main.dart';
import '../widgets/common.dart';

class YouScreen extends StatefulWidget {
  final DangoTheme theme;
  final ValueChanged<DangoTheme> onThemeChanged;
  final double uiScale;
  final ValueChanged<double> onUiScaleChanged;
  final bool matureConsent;
  final ValueChanged<bool> onMatureConsentChanged;
  final VoidCallback? onOpenWebUi;
  const YouScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
    required this.uiScale,
    required this.onUiScaleChanged,
    required this.matureConsent,
    required this.onMatureConsentChanged,
    this.onOpenWebUi,
  });
  @override
  State<YouScreen> createState() => _YouScreenState();
}

class _YouScreenState extends State<YouScreen> {
  late final Future<String> appVersion = UpdateService.currentVersion();
  TitlePreference titlePreference = TitlePrefs.current;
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
  bool lanHasPassword = false;
  List<Map<String, dynamic>> registries = const [];
  Map<String, dynamic> sync = const {};
  Map<String, dynamic> gh = const {};
  Map<String, dynamic> gUser = const {};
  Map<String, dynamic> gCfg = const {};
  Map<String, dynamic> gAuth = const {};
  Map<String, dynamic> offlineDb = const {};
  bool syncLoaded = false;
  bool trackerLoaded = false;
  Map<String, dynamic> tracker = const {};
  Map<String, dynamic> malCfg = const {};
  String trackerMsg = '';
  String activeTracker = 'anilist';
  String syncMsg = '';
  final nameCtrl = TextEditingController();
  final currentPwCtrl = TextEditingController();
  final newPwCtrl = TextEditingController();
  final hintCtrl = TextEditingController();
  final newProfileNameCtrl = TextEditingController();
  final newProfilePwCtrl = TextEditingController();
  final newProfileHintCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ct = AppContentScope.of(context).contentType;
    _loadContentSettings(ct);
  }

  Future<void> _loadContentSettings(AppContentType ct) async {
    final ignoreKey = switch (ct) {
      AppContentType.tv => 'tvIgnoreAdultContent',
      AppContentType.manga => 'mangaIgnoreAdultContent',
      AppContentType.asmr => 'asmrIgnoreAdultContent',
      AppContentType.anime => 'ignoreAdultContent',
    };
    final listOnlyKey = switch (ct) {
      AppContentType.tv => 'tvCwWatchlistOnly',
      AppContentType.manga => 'mangaCwWatchlistOnly',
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
    hintCtrl.dispose();
    newProfileNameCtrl.dispose();
    newProfilePwCtrl.dispose();
    newProfileHintCtrl.dispose();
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
      if (!mounted) return;
      final ct = AppContentScope.of(context).contentType;
      final listOnlyKey = switch (ct) {
        AppContentType.tv => 'tvCwWatchlistOnly',
        AppContentType.manga => 'mangaCwWatchlistOnly',
        AppContentType.asmr => 'asmrCwWatchlistOnly',
        AppContentType.anime => 'cwWatchlistOnly',
      };
      final ignoreKey = switch (ct) {
        AppContentType.tv => 'tvIgnoreAdultContent',
        AppContentType.manga => 'mangaIgnoreAdultContent',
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
        DangoApi.I.getSetting('titlePreference').catchError((_) => null),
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
        titlePreference = TitlePrefs.parse(results[9]?.toString());
        TitlePrefs.current = titlePreference;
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
      if (syncLoaded || tab == 4) await _loadSync();
    } catch (e) {
      if (mounted) {
        setState(() {
          error = '$e';
          loading = false;
        });
      }
    }
  }

  Future<void> _setTitlePreference(TitlePreference next) async {
    setState(() {
      titlePreference = next;
      TitlePrefs.current = next;
    });
    try {
      await DangoApi.I.setSetting('titlePreference', next.name);
    } catch (e) {
      if (mounted) setState(() => msg = 'Could not save title preference: $e');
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
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 8),
          child,
        ],
      ),
    ),
  );

  ImageProvider? _avatarImage(Profile? p) => avatarImageProvider(p?.image);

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

  void _selectTab(int t) {
    setState(() {
      tab = t;
      msg = '';
    });
    if (t == 3) _loadTrackers();
    if (t == 4 && !syncLoaded) _loadSync();
  }

  List<Widget> _tabContent(bool owner, ColorScheme scheme, int tab) {
    if (tab == 0) return _profileTab(owner);
    if (tab == 1) return _appearanceTab(scheme);
    if (tab == 2) return _settingsTab(owner);
    if (tab == 3) return _trackersTab(owner, scheme);
    if (tab == 4) return _syncTab(owner, scheme);
    if (owner && tab == 5) return _adminTab(scheme);
    return const [];
  }

  Widget _tabButton(
    (IconData, String) t,
    int i,
    bool active, {
    bool compact = false,
    bool fill = true,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final fg = active ? scheme.primary : scheme.onSurfaceVariant;
    final button = Material(
      color: active
          ? scheme.primary.withValues(alpha: 0.10)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _selectTab(i),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 14,
            vertical: compact ? 10 : 12,
          ),
          child: Row(
            mainAxisSize: compact || !fill
                ? MainAxisSize.min
                : MainAxisSize.max,
            mainAxisAlignment: compact
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              Icon(t.$1, size: 20, color: fg),
              if (!compact) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    t.$2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w600, color: fg),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return compact ? Tooltip(message: t.$2, child: button) : button;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final owner = profile?.owner == true;
    final tabs = <(IconData, String)>[
      (Icons.person_outline, 'Profile'),
      (Icons.palette_outlined, 'Appearance'),
      (Icons.tune, 'Settings'),
      (Icons.swap_horiz, 'Trackers'),
      (Icons.sync, 'Sync & Data'),
      if (owner) (Icons.admin_panel_settings_outlined, 'Admin'),
    ];
    final activeTab = tab >= tabs.length ? 0 : tab;
    final content = _tabContent(owner, scheme, activeTab);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Settings',
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Manage your preferences and data synchronization',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
            ],
          ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!, style: TextStyle(color: scheme.error)),
            ),
          if (msg.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(msg, style: TextStyle(color: scheme.primary)),
            ),
          const SizedBox(height: 12),
          if (loading) const LinearProgressIndicator(),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, c) {
              final wide = c.maxWidth >= Breakpoints.desktop;
              if (wide) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 240,
                      child: Column(
                        children: [
                          for (var i = 0; i < tabs.length; i++) ...[
                            _tabButton(tabs[i], i, i == activeTab),
                            if (i != tabs.length - 1) const SizedBox(height: 4),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 24),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: content,
                      ),
                    ),
                  ],
                );
              }
              final showLabels = c.maxWidth >= 480;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  LayoutBuilder(
                    builder: (context, strip) => SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minWidth: strip.maxWidth),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (var i = 0; i < tabs.length; i++) ...[
                              _tabButton(
                                tabs[i],
                                i,
                                i == activeTab,
                                compact: !showLabels,
                                fill: false,
                              ),
                              if (i != tabs.length - 1)
                                const SizedBox(width: 4),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...content,
                ],
              );
            },
          ),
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
              Flexible(
                child: Wrap(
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
          TextField(
            controller: hintCtrl,
            decoration: InputDecoration(
              labelText: 'Password hint (optional)',
              hintText: (profile?.hint.isNotEmpty ?? false)
                  ? 'Current: ${profile!.hint}'
                  : 'Shown on the login screen',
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
                        hint: hintCtrl.text,
                      );
                      if (!mounted) return;
                      currentPwCtrl.clear();
                      newPwCtrl.clear();
                      hintCtrl.clear();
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
      Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonal(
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
            TextField(
              controller: newProfileHintCtrl,
              decoration: const InputDecoration(
                labelText: 'Password hint (optional)',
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
                          newProfileHintCtrl.text,
                        );
                        newProfileNameCtrl.clear();
                        newProfilePwCtrl.clear();
                        newProfileHintCtrl.clear();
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
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.protected ? 'Password protected' : 'No password'),
                    Wrap(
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
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final t in DangoTheme.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: InkWell(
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
                              Icon(
                                Icons.check,
                                color: scheme.primary,
                                size: 18,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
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
          _DisplayScaleSlider(
            value: widget.uiScale,
            onChanged: widget.onUiScaleChanged,
          ),
        ],
      ),
    ),
    _card(
      'Web interface',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            canEmbedWebUi
                ? 'Use the browser-based UI instead of the native one. Swipe in from either edge to return to native.'
                : 'Open the browser-based UI in your browser.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          FilledButton.tonal(
            onPressed: () async {
              if (canEmbedWebUi) {
                widget.onOpenWebUi?.call();
              } else {
                await launchUrl(
                  Uri.parse(webUiUrl),
                  mode: LaunchMode.externalApplication,
                );
              }
            },
            child: Text(
              canEmbedWebUi ? 'Switch to web UI' : 'Open web UI in browser',
            ),
          ),
        ],
      ),
    ),
    _card(
      'Title language',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Used for titles across the app.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<TitlePreference>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: TitlePreference.name,
                  label: Text('Romaji'),
                ),
                ButtonSegment(
                  value: TitlePreference.nativeName,
                  label: Text('Native'),
                ),
                ButtonSegment(
                  value: TitlePreference.englishName,
                  label: Text('English'),
                ),
              ],
              selected: {titlePreference},
              onSelectionChanged: (s) => _setTitlePreference(s.first),
            ),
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
      AppContentType.manga => 'mangaIgnoreAdultContent',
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
      } else if (contentType == AppContentType.manga) {
        purgeCount = await DangoApi.I.mangaProgressAdultCount();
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
          } else if (contentType == AppContentType.manga) {
            await DangoApi.I.mangaProgressPurgeAdult();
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
      AppContentType.manga => 'Reading List',
      _ => 'Watchlist',
    };
    final continueLabel = switch (ct) {
      AppContentType.asmr => 'Continue Listening',
      AppContentType.manga => 'Continue Reading',
      _ => 'Continue Watching',
    };
    final listNoun = switch (ct) {
      AppContentType.tv => 'TV watchlist',
      AppContentType.asmr => 'listening list',
      AppContentType.manga => 'reading list',
      _ => 'watchlist',
    };
    final continueNoun = switch (ct) {
      AppContentType.asmr => 'continue listening',
      AppContentType.manga => 'continue reading',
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
                  AppContentType.manga => 'mangaCwWatchlistOnly',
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
              subtitle: FutureBuilder<String>(
                future: appVersion,
                builder: (context, snap) =>
                    Text('Version ${snap.data ?? '...'}'),
              ),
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

  Future<void> _loadTrackers() async {
    try {
      final results = await Future.wait<dynamic>([
        DangoApi.I.trackerStatus().catchError((_) => <String, dynamic>{}),
        DangoApi.I.trackerMalConfig().catchError((_) => <String, dynamic>{}),
        DangoApi.I.getSetting('active_tracker_provider').catchError((_) => ''),
      ]);
      if (!mounted) return;
      final t = Map<String, dynamic>.from(results[0] as Map);
      final aConn = (t['anilist'] as Map?)?['connected'] == true;
      final mConn = (t['mal'] as Map?)?['connected'] == true;
      final raw = (results[2] ?? '').toString();
      final active = (raw == 'mal' && mConn) || (raw == 'anilist' && aConn)
          ? raw
          : (aConn ? 'anilist' : (mConn ? 'mal' : 'anilist'));
      setState(() {
        tracker = t;
        malCfg = Map<String, dynamic>.from(results[1] as Map);
        activeTracker = active;
        trackerLoaded = true;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          trackerMsg = '$e';
          trackerLoaded = true;
        });
      }
    }
  }

  List<Widget> _trackersTab(bool owner, ColorScheme scheme) {
    final anilist = tracker['anilist'] is Map
        ? Map<String, dynamic>.from(tracker['anilist'] as Map)
        : const <String, dynamic>{};
    final mal = tracker['mal'] is Map
        ? Map<String, dynamic>.from(tracker['mal'] as Map)
        : const <String, dynamic>{};
    final aConn = anilist['connected'] == true;
    final mConn = mal['connected'] == true;
    final aUser = anilist['user'] is Map
        ? Map<String, dynamic>.from(anilist['user'] as Map)
        : null;
    final mUser = mal['user'] is Map
        ? Map<String, dynamic>.from(mal['user'] as Map)
        : null;
    return [
      if (!trackerLoaded) const LinearProgressIndicator(),
      if (trackerMsg.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(trackerMsg, style: TextStyle(color: scheme.primary)),
        ),
      if (aConn && mConn)
        _card(
          'Active tracker',
          DropdownButtonFormField<String>(
            initialValue: activeTracker,
            decoration: const InputDecoration(border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: 'anilist', child: Text('AniList')),
              DropdownMenuItem(value: 'mal', child: Text('MyAnimeList')),
            ],
            onChanged: busy
                ? null
                : (v) async {
                    if (v == null) return;
                    setState(() {
                      activeTracker = v;
                      trackerMsg = '';
                    });
                    try {
                      await DangoApi.I.setSetting('active_tracker_provider', v);
                      setState(
                        () => trackerMsg = v == 'mal'
                            ? 'Active tracker: MyAnimeList'
                            : 'Active tracker: AniList',
                      );
                    } catch (e) {
                      setState(() => trackerMsg = '$e');
                    }
                  },
          ),
        ),
      _card(
        'AniList',
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (anilist['connected'] == true && aUser != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _avatar(
                  Profile(
                    '',
                    (aUser['name'] ?? 'AniList').toString(),
                    false,
                    false,
                    image: (aUser['avatar'] ?? '').toString(),
                  ),
                  radius: 18,
                ),
                title: Text((aUser['name'] ?? 'AniList').toString()),
                subtitle: const Text('2-way sync ready'),
                trailing: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() {
                            busy = true;
                            trackerMsg = '';
                          });
                          try {
                            await DangoApi.I.trackerAnilistDisconnect();
                            await _loadTrackers();
                            setState(
                              () => trackerMsg = 'Disconnected from AniList',
                            );
                          } catch (e) {
                            setState(() => trackerMsg = '$e');
                          } finally {
                            if (mounted) setState(() => busy = false);
                          }
                        },
                  child: const Text('Disconnect'),
                ),
              )
            else ...[
              const Text(
                'Connect AniList for 2-way progress & status sync. '
                'Login opens in browser; complete it then tap Check status.',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: busy ? null : () => _anilistConnectDialog(),
                    child: const Text('Connect'),
                  ),
                  OutlinedButton(
                    onPressed: _loadTrackers,
                    child: const Text('Check status'),
                  ),
                ],
              ),
            ],
            if (aConn && activeTracker != 'anilist')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Not the active tracker - sync disabled.',
                  style: TextStyle(color: scheme.tertiary),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: busy || !aConn || activeTracker != 'anilist'
                      ? null
                      : () => _runTrackerSync('anilist'),
                  child: const Text('Sync Anime'),
                ),
                FilledButton.tonal(
                  onPressed: busy || !aConn || activeTracker != 'anilist'
                      ? null
                      : () => _runTrackerSync('anilist-manga'),
                  child: const Text('Sync Manga'),
                ),
              ],
            ),
          ],
        ),
      ),
      _card(
        'MyAnimeList',
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mal['connected'] == true && mUser != null)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _avatar(
                  Profile(
                    '',
                    (mUser['name'] ?? 'MAL').toString(),
                    false,
                    false,
                    image: (mUser['avatar'] ?? '').toString(),
                  ),
                  radius: 18,
                ),
                title: Text((mUser['name'] ?? 'MyAnimeList').toString()),
                subtitle: const Text('2-way sync ready'),
                trailing: OutlinedButton(
                  onPressed: busy
                      ? null
                      : () async {
                          setState(() {
                            busy = true;
                            trackerMsg = '';
                          });
                          try {
                            await DangoApi.I.trackerMalDisconnect();
                            await _loadTrackers();
                            setState(
                              () =>
                                  trackerMsg = 'Disconnected from MyAnimeList',
                            );
                          } catch (e) {
                            setState(() => trackerMsg = '$e');
                          } finally {
                            if (mounted) setState(() => busy = false);
                          }
                        },
                  child: const Text('Disconnect'),
                ),
              )
            else ...[
              const Text(
                'Connect MyAnimeList for 2-way sync. Login opens in browser; '
                'complete it then tap Check status.',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.tonal(
                    onPressed: busy ? null : () => _malConnectDialog(),
                    child: const Text('Connect'),
                  ),
                  OutlinedButton(
                    onPressed: _loadTrackers,
                    child: const Text('Check status'),
                  ),
                ],
              ),
            ],
            if (mConn && activeTracker != 'mal')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'Not the active tracker - sync disabled.',
                  style: TextStyle(color: scheme.tertiary),
                ),
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonal(
                  onPressed: busy || !mConn || activeTracker != 'mal'
                      ? null
                      : () => _runTrackerSync('mal'),
                  child: const Text('Sync Anime'),
                ),
                FilledButton.tonal(
                  onPressed: busy || !mConn || activeTracker != 'mal'
                      ? null
                      : () => _runTrackerSync('mal-manga'),
                  child: const Text('Sync Manga'),
                ),
              ],
            ),
            if (owner && mal['connected'] != true) ...[
              const Divider(height: 24),
              Text(
                'MAL App Config',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 4),
              Text(
                malCfg['mode'] == 'worker'
                    ? "Using dango's app by default. Add custom Client ID+Secret only if needed."
                    : 'No shipped app in this build; custom Client ID+Secret required.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    ];
  }

  Future<void> _runTrackerSync(String kind) async {
    setState(() {
      busy = true;
      trackerMsg = 'Syncing...';
    });
    try {
      Map<String, dynamic> res;
      if (kind == 'anilist') {
        res = await DangoApi.I.trackerSync(provider: 'anilist');
      } else if (kind == 'mal') {
        res = await DangoApi.I.trackerSync(provider: 'mal');
      } else if (kind == 'anilist-manga') {
        res = await DangoApi.I.trackerMangaSync();
      } else {
        res = await DangoApi.I.trackerMangaMalSync();
      }
      final s = res['summary'] is Map
          ? Map<String, dynamic>.from(res['summary'] as Map)
          : res;
      setState(
        () => trackerMsg =
            'Pushed ${s['pushed'] ?? 0} · Pulled ${s['pulled'] ?? 0} · Merged ${s['merged'] ?? 0} · Unchanged ${s['unchanged'] ?? 0}',
      );
    } catch (e) {
      setState(() => trackerMsg = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _anilistConnectDialog() async {
    final cfg = await DangoApi.I.trackerAnilistConfig().catchError(
      (_) => const <String, dynamic>{},
    );
    if (!mounted) return;
    final savedId = (cfg['clientId'] ?? '').toString().trim();
    final tokenCtl = TextEditingController();
    final idCtl = TextEditingController(text: savedId);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect AniList'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Open AniList auth in browser, approve, then tap Copy token on the callback page and paste it here. '
                'If you complete login in the web UI, just tap Check status.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: idCtl,
                decoration: const InputDecoration(
                  labelText: 'AniList Client ID',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: tokenCtl,
                decoration: const InputDecoration(
                  labelText: 'Access token (optional paste)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          OutlinedButton(
            onPressed: () async {
              final id = idCtl.text.trim();
              if (id.isEmpty) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text('Enter AniList Client ID first.'),
                    ),
                  );
                }
                return;
              }
              await DangoApi.I.setSetting('tracker_anilist_client_id', id);
              final state = Uri.encodeComponent(
                '${DangoApi.I.baseUrl}/api/tracker/anilist/callback',
              );
              final url = Uri.parse(
                'https://anilist.co/api/v2/oauth/authorize?client_id=${Uri.encodeComponent(id)}&response_type=token&state=$state',
              );
              await launchUrl(url, mode: LaunchMode.externalApplication);
            },
            child: const Text('Open browser'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Save token'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final token = tokenCtl.text.trim();
    if (token.isEmpty) {
      await _loadTrackers();
      return;
    }
    setState(() {
      busy = true;
      trackerMsg = '';
    });
    try {
      await DangoApi.I.trackerAnilistAuth(token);
      await _loadTrackers();
      setState(() => trackerMsg = 'AniList connected');
    } catch (e) {
      setState(() => trackerMsg = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _malConnectDialog() async {
    final idCtl = TextEditingController(
      text: (malCfg['clientId'] ?? '').toString(),
    );
    final secretCtl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Connect MyAnimeList'),
        content: SizedBox(
          width: 520,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'MAL login opens in browser and redirects to the server callback. '
                'Complete it, then tap Check status.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: idCtl,
                decoration: const InputDecoration(
                  labelText: 'Client ID (optional if using dango app)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: secretCtl,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Client secret (only for custom app)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Connect'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() {
      busy = true;
      trackerMsg = '';
    });
    try {
      final id = idCtl.text.trim();
      final secret = secretCtl.text.trim();
      if (secret.isNotEmpty ||
          (id.isNotEmpty && id != (malCfg['clientId'] ?? '').toString())) {
        await DangoApi.I.trackerMalSaveConfig(
          clientId: id,
          clientSecret: secret.isEmpty ? null : secret,
        );
      }
      final res = await DangoApi.I.trackerMalLogin(
        '${DangoApi.I.baseUrl}/api/tracker/mal/callback',
      );
      final url = (res['url'] ?? '').toString();
      if (url.isNotEmpty) {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
        setState(
          () => trackerMsg =
              'Complete MAL login in browser, then tap Check status.',
        );
      }
      await _loadTrackers();
    } catch (e) {
      setState(() => trackerMsg = '$e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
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
          crossAxisAlignment: CrossAxisAlignment.stretch,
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

  bool _showAllRegistries = false;

  List<Widget> _adminTab(ColorScheme scheme) => [
    _card(
      'LAN Lock',
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(lanHasPassword ? 'Password set' : 'No password set'),
            subtitle: const Text(
              'Require password for this server on LAN/devices.',
            ),
          ),
          Wrap(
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
        ],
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
          for (final r in registries.take(
            _showAllRegistries ? registries.length : 4,
          ))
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
                            final url = await _matureUrlFor(context, r, v);
                            if (url == null) return;
                            final next = registries
                                .map(
                                  (x) =>
                                      x['id'].toString() == r['id'].toString()
                                      ? {...x, 'enabled': v, 'url': url}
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
          if (registries.length > 4)
            TextButton(
              onPressed: () =>
                  setState(() => _showAllRegistries = !_showAllRegistries),
              child: Text(
                _showAllRegistries
                    ? 'Show less'
                    : 'View all (${registries.length})',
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
    final hintCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Reset password: ${p.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: 'New password (empty removes)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: hintCtrl,
              decoration: const InputDecoration(
                labelText: 'Password hint (optional)',
                border: OutlineInputBorder(),
              ),
            ),
          ],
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
      await DangoApi.I.profileResetPassword(p.id, ctrl.text, hintCtrl.text);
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

  Future<String?> _matureUrlFor(
    BuildContext ctx,
    Map<String, dynamic> row,
    bool enabled,
  ) async {
    final url = (row['url'] ?? '').toString();
    if (row['id'] != 'mature' || !enabled || url.trim().isNotEmpty) {
      return url;
    }
    try {
      return await DangoApi.I.resolveMatureRegistry();
    } catch (e) {
      if (ctx.mounted) {
        ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e')));
      }
      return null;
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
                                : (v) async {
                                    final row = rows[i];
                                    final url = await _matureUrlFor(
                                      ctx,
                                      row,
                                      v,
                                    );
                                    if (url == null || !ctx.mounted) return;
                                    row['enabled'] = v;
                                    row['url'] = url;
                                    setD(() {});
                                  },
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
                final missingMature = rows.any(
                  (r) =>
                      r['id'] == 'mature' &&
                      r['enabled'] == true &&
                      (r['url'] ?? '').toString().trim().isEmpty,
                );
                if (missingMature) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Mature registry needs a URL; wait for auto-resolution or enter one.',
                      ),
                    ),
                  );
                  return;
                }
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

class _DisplayScaleSlider extends StatelessWidget {
  final double value;
  final ValueChanged<double> onChanged;

  const _DisplayScaleSlider({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final view = View.of(context);
    final maxScale = Breakpoints.maxUiScale(
      view.physicalSize / view.devicePixelRatio,
    );
    final current = value.clamp(1.0, maxScale);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Slider(
          value: current,
          min: 1.0,
          max: maxScale,
          divisions: maxScale > 1.05 ? ((maxScale - 1.0) * 20).round() : null,
          label: '${(current * 100).round()}%',
          onChanged: maxScale > 1.0 ? onChanged : null,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('100%', style: TextStyle(color: scheme.onSurfaceVariant)),
            Text(
              '${(current * 100).round()}%',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            Text(
              '${(maxScale * 100).round()}%',
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
        if (maxScale < 3.0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Zoom is limited on small windows to keep the layout stable.',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}
