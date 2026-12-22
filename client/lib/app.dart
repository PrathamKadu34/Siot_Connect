import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'navigation/app_router.dart';
import 'state/auth_controller.dart';
import 'state/providers.dart';

class SiotConnectApp extends ConsumerStatefulWidget {
  const SiotConnectApp({super.key});

  @override
  ConsumerState<SiotConnectApp> createState() => _SiotConnectAppState();
}

class _SiotConnectAppState extends ConsumerState<SiotConnectApp> {
  ProviderSubscription<AuthState>? _authSubscription;

  @override
  void initState() {
    super.initState();
    // Trigger GoRouter re-evaluation on every authentication state change.
    _authSubscription = ref.listen<AuthState>(authControllerProvider, (_, __) {
      ref.read(authRefreshNotifierProvider).value++;
    });
  }

  @override
  void dispose() {
    _authSubscription?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsControllerProvider);
    final router = ref.watch(appRouterProvider);

    return MaterialApp.router(
      title: 'SIOT CONNECT',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: settings.themeMode,
      routerConfig: router,
    );
  }
}
