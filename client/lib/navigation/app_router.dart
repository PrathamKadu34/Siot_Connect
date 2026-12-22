import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/academic/academic_screen.dart';
import '../features/assignments/assignments_screen.dart';
import '../features/attendance/attendance_screen.dart';
import '../features/auth/approval_screen.dart';
import '../features/auth/login_screen.dart';
import '../features/auth/registration_screen.dart';
import '../features/campus_map/campus_map_screen.dart';
import '../features/certificates/certificates_screen.dart';
import '../features/complaints/complaints_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/help/help_screen.dart';
import '../features/learning/learning_hub_screen.dart';
import '../features/notices/notices_screen.dart';
import '../features/notifications/notifications_screen.dart';
import '../features/profile/profile_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/shell/app_shell.dart';
import '../features/splash/splash_screen.dart';
import '../features/analytics/analytics_screen.dart';
import '../features/users/user_directory_screen.dart';
import '../state/auth_controller.dart';
import '../state/providers.dart';
import 'navigation_items.dart';
import 'route_paths.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final refresh = ref.read(authRefreshNotifierProvider);

  return GoRouter(
    initialLocation: RoutePaths.splash,
    refreshListenable: refresh,
    debugLogDiagnostics: false,
    redirect: (context, state) {
      final auth = ref.read(authControllerProvider);
      final location = state.matchedLocation;
      const publicPaths = {RoutePaths.splash, RoutePaths.login, RoutePaths.register};

      if (auth.status == AuthStatus.restoring && location == RoutePaths.splash) {
        return null;
      }
      if (!auth.isAuthenticated) {
        return publicPaths.contains(location) ? null : RoutePaths.login;
      }
      if (publicPaths.contains(location)) return RoutePaths.dashboard;
      if (location == RoutePaths.dashboard) return null;
      final allowed = implementedNavigationItems(auth.user!.role)
          .any((item) => item.path == location);
      return allowed ? null : RoutePaths.dashboard;
    },
    routes: [
      GoRoute(path: RoutePaths.splash, builder: (_, __) => const SplashScreen()),
      GoRoute(path: RoutePaths.login, builder: (_, __) => const LoginScreen()),
      GoRoute(path: RoutePaths.register, builder: (_, __) => const RegistrationScreen()),
      ShellRoute(
        builder: (_, state, child) => AppShell(
          location: state.matchedLocation,
          child: child,
        ),
        routes: [
          GoRoute(path: RoutePaths.dashboard, builder: (_, __) => const DashboardScreen()),
          GoRoute(path: RoutePaths.analytics, builder: (_, __) => const AnalyticsScreen()),
          GoRoute(path: RoutePaths.approvals, builder: (_, __) => const ApprovalScreen()),
          GoRoute(path: RoutePaths.academic, builder: (_, __) => const AcademicScreen()),
          GoRoute(path: RoutePaths.attendance, builder: (_, __) => const AttendanceScreen()),
          GoRoute(path: RoutePaths.notices, builder: (_, __) => const NoticesScreen()),
          GoRoute(path: RoutePaths.assignments, builder: (_, __) => const AssignmentsScreen()),
          GoRoute(path: RoutePaths.learning, builder: (_, __) => const LearningHubScreen()),
          GoRoute(path: RoutePaths.map, builder: (_, __) => const CampusMapScreen()),
          GoRoute(path: RoutePaths.complaints, builder: (_, __) => const ComplaintsScreen()),
          GoRoute(path: RoutePaths.notifications, builder: (_, __) => const NotificationsScreen()),
          GoRoute(path: RoutePaths.certificates, builder: (_, __) => const CertificatesScreen()),
          GoRoute(path: RoutePaths.users, builder: (_, __) => const UserDirectoryScreen()),
          GoRoute(path: RoutePaths.profile, builder: (_, __) => const ProfileScreen()),
          GoRoute(path: RoutePaths.settings, builder: (_, __) => const SettingsScreen()),
          GoRoute(path: RoutePaths.help, builder: (_, __) => const HelpScreen()),
        ],
      ),
    ],
    errorBuilder: (_, state) => Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 16),
              Text('Page not found', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text('No route matches ${state.uri}'),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => context.go(RoutePaths.dashboard),
                child: const Text('Back to dashboard'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
});
