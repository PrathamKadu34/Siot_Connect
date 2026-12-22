import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siot_connect/core/responsive/breakpoints.dart';
import 'package:siot_connect/core/responsive/adaptive_scaffold.dart';
import 'package:siot_connect/domain/entities/role.dart';
import 'package:siot_connect/domain/entities/user_account.dart';
import 'package:siot_connect/navigation/navigation_items.dart';
import 'package:siot_connect/navigation/route_paths.dart';

Widget _harness({required double width, required bool isDark}) {
  final user = UserAccount(
    id: 'u1',
    email: 'test@siot.edu',
    fullName: 'Test User',
    role: AppRole.hod,
    departmentId: 'IT',
    status: 'active',
  );
  return MediaQuery(
    data: MediaQueryData(size: Size(width, 900)),
    child: MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: AdaptiveScaffold(
        currentPath: RoutePaths.dashboard,
        title: 'Dashboard',
        items: implementedNavigationItems(user.role),
        user: user,
        onNavigate: (_) {},
        onSignOut: () {},
        onToggleTheme: () {},
        isOnline: true,
        isDark: isDark,
        child: const Text('Dashboard content'),
      ),
    ),
  );
}

void main() {
  testWidgets('compact width renders bottom navigation', (tester) async {
    await tester.pumpWidget(_harness(width: 390, isDark: false));
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationDrawer), findsNothing);
    expect(find.text('Dashboard content'), findsOneWidget);
  });

  testWidgets('medium width renders navigation rail', (tester) async {
    await tester.pumpWidget(_harness(width: 800, isDark: false));
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('expanded width renders persistent navigation drawer', (tester) async {
    await tester.pumpWidget(_harness(width: 1440, isDark: true));
    expect(find.byType(NavigationDrawer), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('SIOT CONNECT'), findsOneWidget);
  });

  test('Breakpoints classify widths consistently', () {
    expect(Breakpoints.mobileMax, 600);
    expect(Breakpoints.tabletMax, 1024);
    expect(Breakpoints.drawerWidth, 280);
  });
}
