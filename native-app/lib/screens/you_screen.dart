import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/models.dart';
import '../core/theme.dart';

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
              leading: const Icon(Icons.info_outline),
              title: const Text('About Dango'),
              subtitle: const Text('Version, license, credits'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const AboutDangoScreen()),
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'dango_native 1.0.0',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class AboutDangoScreen extends StatelessWidget {
  const AboutDangoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('About Dango')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Dango',
            style: Theme.of(context).textTheme.headlineMedium
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Local-first anime app focused on performance, privacy, and personal library tracking.',
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.tag),
              title: const Text('Version'),
              subtitle: const Text('1.0.0+1'),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.balance),
              title: const Text('License'),
              subtitle: const Text('MIT'),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.code),
              title: const Text('Source'),
              subtitle: const Text('github.com/serifpersia/dango'),
            ),
          ),
          const SizedBox(height: 16),
          Text('Credits', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Card(
            child: ListTile(
              title: Text('serifpersia'),
              subtitle: Text('Creator & maintainer'),
            ),
          ),
          const Card(
            child: ListTile(
              title: Text('Contributors & community'),
              subtitle: Text(
                'Thanks to everyone reporting issues, testing, and improving Dango.',
              ),
            ),
          ),
          const Card(
            child: ListTile(
              title: Text('Open source libraries'),
              subtitle: Text(
                'Flutter, media_kit, and the packages in pubspec.yaml.',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
