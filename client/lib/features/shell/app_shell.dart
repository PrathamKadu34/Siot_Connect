import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/responsive/adaptive_scaffold.dart';
import '../../navigation/navigation_items.dart';
import '../../navigation/route_paths.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';

class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.child, required this.location});

  final Widget child;
  final String location;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    final settings = ref.watch(settingsControllerProvider);
    final online = ref.watch(isOnlineProvider).value ?? true;
    final user = auth.user;

    if (user == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final items = implementedNavigationItems(user.role);
    final index = items.indexWhere((i) => i.path == location);
    final title = index >= 0 ? items[index].label : 'SIOT CONNECT';

    Future<void> confirmSignOut() async {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Sign out?'),
          content: const Text('Your local session will be ended. You will need to sign in again.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Sign out'),
            ),
          ],
        ),
      );
      if (confirmed == true && context.mounted) {
        await ref.read(authControllerProvider.notifier).logout();
        if (context.mounted) context.go(RoutePaths.login);
      }
    }

    return AdaptiveScaffold(
      currentPath: location,
      title: title,
      items: items,
      user: user,
      isOnline: online,
      isDark: settings.themeMode == ThemeMode.dark ||
          (settings.themeMode == ThemeMode.system &&
              MediaQuery.platformBrightnessOf(context) == Brightness.dark),
      onNavigate: (path) => context.go(path),
      onSignOut: confirmSignOut,
      onToggleTheme: () {
        final isDarkNow = settings.themeMode == ThemeMode.dark ||
            (settings.themeMode == ThemeMode.system &&
                MediaQuery.platformBrightnessOf(context) == Brightness.dark);
        ref.read(settingsControllerProvider.notifier)
            .setThemeMode(isDarkNow ? ThemeMode.light : ThemeMode.dark);
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!online) _OfflineBanner(),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(children: [
        Icon(Icons.wifi_off, size: 18, color: colors.onErrorContainer),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            'Offline — cached information only. Server actions are disabled until reconnected.',
            style: TextStyle(fontSize: 13, color: colors.onErrorContainer),
          ),
        ),
      ]),
    );
  }
}
