import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../navigation/route_paths.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsControllerProvider);
    final online = ref.watch(isOnlineProvider).value ?? true;
    final auth = ref.watch(authControllerProvider);

    return ListView(
      padding: EdgeInsets.zero,
      children: [
        const SectionHeader(
          title: 'Settings',
          subtitle: 'Appearance, connectivity and session preferences',
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Appearance', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.system, label: Text('System'), icon: Icon(Icons.brightness_auto)),
                    ButtonSegment(value: ThemeMode.light, label: Text('Light'), icon: Icon(Icons.light_mode)),
                    ButtonSegment(value: ThemeMode.dark, label: Text('Dark'), icon: Icon(Icons.dark_mode)),
                  ],
                  selected: {settings.themeMode},
                  onSelectionChanged: (selected) {
                    ref.read(settingsControllerProvider.notifier)
                        .setThemeMode(selected.first);
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              SwitchListTile(
                title: const Text('Offline read cache'),
                subtitle: const Text(
                  'Keep cached academic data available offline. Server transactions remain disabled offline.',
                ),
                value: settings.offlineCacheEnabled,
                onChanged: (value) => ref
                    .read(settingsControllerProvider.notifier)
                    .setOfflineCache(value),
              ),
              ListTile(
                leading: Icon(online ? Icons.wifi : Icons.wifi_off),
                title: const Text('Connection status'),
                trailing: Text(online ? 'Online' : 'Offline',
                    style: Theme.of(context).textTheme.labelLarge),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: const Text('API endpoint'),
                subtitle: Text(AppStrings.apiBaseUrl),
              ),
              ListTile(
                leading: const Icon(Icons.storage_outlined),
                title: const Text('Data provider'),
                subtitle: Text(AppStrings.dataProvider == 'dev_local'
                    ? 'Local development provider'
                    : 'REST API (JWT)'),
              ),
              ListTile(
                leading: const Icon(Icons.info_outline),
                title: const Text('Version'),
                trailing: Text('SIOT CONNECT v${AppStrings.appVersion}'),
              ),
              if (auth.user != null)
                ListTile(
                  leading: const Icon(Icons.person_outline),
                  title: const Text('Signed in as'),
                  subtitle: Text('${auth.user!.fullName} · ${auth.user!.role.label}'),
                  onTap: () => context.go(RoutePaths.profile),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () async {
            await ref.read(authControllerProvider.notifier).logout();
            if (context.mounted) {
              ref.read(authRefreshNotifierProvider).value++;
              context.go(RoutePaths.login);
            }
          },
          icon: const Icon(Icons.logout_outlined),
          label: const Text('Sign out'),
        ),
      ],
    );
  }
}
