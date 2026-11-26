import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../core/theme.dart';
import 'server_gate.dart';

class YouScreen extends StatefulWidget {
  final DangoTheme theme;
  final ValueChanged<DangoTheme> onThemeChanged;

  const YouScreen({
    super.key,
    required this.theme,
    required this.onThemeChanged,
  });

  @override
  State<YouScreen> createState() => _YouScreenState();
}

class _YouScreenState extends State<YouScreen> {
  Profile? profile;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final p = await DangoApi.I.currentProfile();
      if (mounted) setState(() => profile = p);
    } catch (e) {
      if (mounted) setState(() => error = '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundImage: profile?.image?.isNotEmpty == true
                    ? NetworkImage(profile!.image!)
                    : null,
                child: profile?.image?.isNotEmpty == true
                    ? null
                    : Text(
                        (profile?.name.isNotEmpty == true
                                ? profile!.name[0]
                                : '?')
                            .toUpperCase(),
                        style: const TextStyle(fontSize: 22),
                      ),
              ),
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
                      profile?.owner == true ? 'Owner' : 'Profile',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    if (error != null)
                      Text(error!, style: TextStyle(color: scheme.error)),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh),
                onPressed: _load,
              ),
            ],
          ),
          const SizedBox(height: 24),
          Text('Palette', style: Theme.of(context).textTheme.titleMedium),
          Text(
            'Taro is the default. Pick a palette that suits you.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final theme in DangoTheme.values)
                InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => widget.onThemeChanged(theme),
                  child: Container(
                    width: 160,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: theme == widget.theme
                          ? scheme.secondaryContainer
                          : scheme.surfaceContainer,
                      border: Border.all(
                        color: theme == widget.theme
                            ? scheme.primary
                            : scheme.outline,
                        width: theme == widget.theme ? 2 : 1,
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 26,
                          height: 26,
                          decoration: BoxDecoration(
                            color: theme.swatch,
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
                                theme.label,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              Text(
                                theme.blurb,
                                style: TextStyle(
                                  fontSize: 11,
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (theme == widget.theme)
                          Icon(Icons.check, color: scheme.primary, size: 18),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 24),
          Card(
            child: ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('Server'),
              subtitle: Text(DangoApi.I.baseUrl ?? 'Not connected'),
              trailing: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => ServerSetupScreen(
                      onConnected: () {
                        Navigator.of(context).pop();
                        _load();
                      },
                    ),
                  ),
                ),
                child: const Text('Change'),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'dango_native 0.1.0',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}
