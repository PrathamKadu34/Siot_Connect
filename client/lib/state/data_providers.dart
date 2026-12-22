import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../domain/entities/department.dart';
import '../domain/entities/user_account.dart';
import 'providers.dart';

/// Institutional metadata from GET /api/v1/meta.
final metaProvider = FutureProvider<List<Department>>((ref) async {
  return ref.read(metaRepositoryProvider).departments();
});

/// Role/department-scoped user directory from GET /api/v1/users.
/// The server derives scope from the JWT — no department filter is sent by the client.
final directoryProvider = FutureProvider<List<UserAccount>>((ref) async {
  final api = ref.read(apiClientProvider);
  final data = await api.get('/api/v1/users');
  final items = (data['items'] as List<dynamic>? ?? const <dynamic>[])
      .cast<Map<String, dynamic>>();
  return items.map(UserAccount.fromJson).toList(growable: false);
});
