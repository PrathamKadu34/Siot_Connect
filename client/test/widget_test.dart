import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siot_connect/core/errors/failures.dart';
import 'package:siot_connect/core/storage/app_preferences.dart';
import 'package:siot_connect/core/storage/session_storage.dart';
import 'package:siot_connect/data/providers/development_data_provider.dart';
import 'package:siot_connect/domain/entities/role.dart';
import 'package:siot_connect/domain/entities/user_account.dart';
import 'package:siot_connect/domain/repositories/repositories.dart';
import 'package:siot_connect/features/auth/login_screen.dart';
import 'package:siot_connect/state/auth_controller.dart';
import 'package:siot_connect/state/providers.dart';

void main() {
  test('AuthController login and logout with injected development provider', () async {
    final user = UserAccount(
      id: 'u_student',
      email: 'student@siot.edu',
      fullName: 'A Student',
      role: AppRole.student,
      departmentId: 'IT',
      status: 'active',
    );
    final provider = DevelopmentDataProvider(
      accounts: {'student@siot.edu': user},
      passwordVerifier: (email, password) => password == 'Valid!Password123',
    );
    final container = ProviderContainer(overrides: [
      authRepositoryProvider.overrideWithValue(provider),
    ]);
    addTearDown(container.dispose);

    final controller = container.read(authControllerProvider.notifier);
    expect(await controller.login(email: 'student@siot.edu', password: 'wrong'), isFalse);
    expect(container.read(authControllerProvider).status, AuthStatus.failure);

    expect(await controller.login(email: 'student@siot.edu', password: 'Valid!Password123'), isTrue);
    expect(container.read(authControllerProvider).user?.role, AppRole.student);

    await controller.logout();
    expect(container.read(authControllerProvider).status, AuthStatus.unauthenticated);
  });

  test('DevelopmentDataProvider contains no hardcoded accounts', () async {
    final provider = DevelopmentDataProvider();
    expect(await provider.restoreSession(), isNull);
    await expectLater(
      provider.login(email: 'admin@siot.edu', password: 'admin123'),
      throwsA(isA<AuthFailure>()),
    );
  });

  testWidgets('LoginScreen validates email and shows auth errors', (tester) async {
    final provider = DevelopmentDataProvider();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authRepositoryProvider.overrideWithValue(provider),
        sessionStorageProvider.overrideWithValue(InMemorySessionStorage()),
        settingsStorageProvider.overrideWithValue(InMemorySettingsStorage()),
        isOnlineProvider.overrideWith((ref) => Stream.value(true)),
      ],
      child: const MaterialApp(home: LoginScreen()),
    ));

    await tester.tap(find.text('Sign in'));
    await tester.pump();
    expect(find.text('Enter your institutional email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(0), 'nobody@siot.edu');
    await tester.enterText(find.byType(TextFormField).at(1), 'Some!Password123');
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(find.text('Invalid email or password'), findsOneWidget);
  });
}
