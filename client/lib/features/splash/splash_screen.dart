import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../navigation/route_paths.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  void _handle(AuthState state) {
    if (!mounted) return;
    if (state.status == AuthStatus.authenticated) {
      ref.read(authRefreshNotifierProvider).value++;
      context.go(RoutePaths.dashboard);
    } else if (state.status == AuthStatus.unauthenticated ||
        state.status == AuthStatus.failure) {
      ref.read(authRefreshNotifierProvider).value++;
      context.go(RoutePaths.login);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _handle(ref.read(authControllerProvider));
    });
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    ref.listen<AuthState>(authControllerProvider, (_, next) => _handle(next));
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      backgroundColor: scheme.primary,
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: scheme.onPrimary.withOpacity(0.12),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(Icons.school, size: 56, color: scheme.onPrimary),
            ),
            const SizedBox(height: 24),
            Text(AppStrings.appName,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.2,
                  color: scheme.onPrimary,
                )),
            const SizedBox(height: 8),
            Text(AppStrings.institution,
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onPrimary.withOpacity(0.85))),
            const SizedBox(height: 36),
            const SizedBox(
              width: 28,
              height: 28,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
          ],
        ),
      ),
    );
  }
}
