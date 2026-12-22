import 'package:connectivity_plus/connectivity_plus.dart';

/// Reports online/offline state to the UI. Server-dependent actions (attendance
/// scanning, submissions) must never be confirmed locally while offline.
class ConnectivityService {
  ConnectivityService({Connectivity? connectivity})
      : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  Stream<bool> get isOnline => _connectivity.onConnectivityChanged.map(
        (results) => results.any((r) => r != ConnectivityResult.none),
      );

  Future<bool> currentOnlineStatus() async {
    final results = await _connectivity.checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  }
}
