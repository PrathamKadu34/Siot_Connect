import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/connectivity/connectivity_service.dart';
import '../core/errors/failures.dart';
import '../core/network/api_client.dart';
import '../core/offline/offline_cache.dart';
import 'auth_controller.dart';
import 'providers.dart';
import 'settings_controller.dart';

/// Platform preferences handle supplied at bootstrap (same pattern as
/// [settingsStorageProvider]).
final offlinePrefsProvider = Provider<SharedPreferences>(
  (ref) => throw UnimplementedError('Override offlinePrefsProvider in bootstrap'),
);

/// User-scoped offline read cache and pending-action queue.
final offlineCacheProvider = Provider<OfflineCache>((ref) {
  return SharedPrefsOfflineCache(
    ref.watch(offlinePrefsProvider),
    userId: ref.watch(authControllerProvider).user?.id,
  );
});

class SyncState {
  const SyncState({
    required this.online,
    required this.pendingCount,
    this.lastSyncedAt,
    this.message,
  });

  final bool online;
  final int pendingCount;
  final String? lastSyncedAt;
  final String? message;
}

/// Coordinates connectivity, read caching and queued write actions.
/// Offline writes are never reported as server-confirmed; they stay in the
/// queue until a real API call succeeds.
class SyncController extends StateNotifier<SyncState> {
  SyncController(this._ref, {OfflineCache? cache})
      : _cache = cache ?? _ref.read(offlineCacheProvider),
        super(const SyncState(online: true, pendingCount: 0)) {
    _hydrate();
  }

  final Ref _ref;
  final OfflineCache _cache;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> _hydrate() async {
    try {
      await _cache.ready();
      final count = (await _cache.pendingQueue()).length;
      if (!_disposed) {
        state = SyncState(
          online: state.online,
          pendingCount: count,
          lastSyncedAt: state.lastSyncedAt,
          message: state.message,
        );
      }
    } catch (_) {
      // Cache unavailable: keep state usable and retry on next sync.
    }
  }

  Future<bool> _checkOnline() async {
    try {
      return await _ref.read(connectivityServiceProvider).currentOnlineStatus();
    } catch (_) {
      return false;
    }
  }

  Future<void> refreshConnectivity() async {
    final online = await _checkOnline();
    await _cache.ready();
    final count = (await _cache.pendingQueue()).length;
    if (_disposed) return;
    state = SyncState(
      online: online,
      pendingCount: count,
      lastSyncedAt: state.lastSyncedAt,
      message: !online
          ? (count > 0 ? 'Queued — will sync when online' : 'You are offline')
          : state.message,
    );
    if (online && count > 0) await syncPending();
  }

  /// Queues [payload] for [endpoint] and attempts immediate delivery when
  /// online. Returns true only when the server confirms the write.
  Future<bool> enqueueAndSync(
    String endpoint,
    Map<String, dynamic> payload,
  ) async {
    await _cache.ready();
    await _cache.enqueue(endpoint, payload);
    return syncPending();
  }

  /// Drains the queue in FIFO order. Auth/permission failures drop the
  /// offending item; connectivity and server failures keep it for retry.
  Future<bool> syncPending() async {
    await _cache.ready();
    var online = await _checkOnline();
    if (!online) {
      final count = (await _cache.pendingQueue()).length;
      if (!_disposed) {
        state = SyncState(
          online: false,
          pendingCount: count,
          lastSyncedAt: state.lastSyncedAt,
          message: 'Queued — will sync when online',
        );
      }
      return false;
    }

    final api = _ref.read(apiClientProvider);
    var synced = 0;
    String? failureMessage;

    while (true) {
      final queue = await _cache.pendingQueue();
      if (queue.isEmpty) break;
      final item = queue.first;
      final endpoint = item['endpoint'] as String?;
      final payload = item['payload'];
      if (endpoint == null || payload is! Map<String, dynamic>) {
        await _cache.dequeue();
        failureMessage = 'Dropped an invalid queued action';
        continue;
      }
      try {
        await api.post(endpoint, payload);
        await _cache.dequeue();
        synced++;
      } on AuthFailure catch (e) {
        await _cache.dequeue();
        failureMessage = e.message;
        break;
      } on PermissionFailure catch (e) {
        await _cache.dequeue();
        failureMessage = e.message;
        break;
      } on OfflineFailure {
        online = false;
        failureMessage = 'Queued — will sync when online';
        break;
      } on Failure catch (e) {
        failureMessage = e.message;
        break;
      }
    }

    final count = (await _cache.pendingQueue()).length;
    final lastSynced = synced > 0
        ? DateTime.now().toIso8601String()
        : state.lastSyncedAt;
    final message = failureMessage ??
        (synced > 0 ? 'Queued actions synced' : state.message);
    if (!_disposed) {
      state = SyncState(
        online: online,
        pendingCount: count,
        lastSyncedAt: lastSynced,
        message: message,
      );
    }
    return failureMessage == null;
  }

  /// Caches non-sensitive academic read responses when enabled in settings.
  Future<void> cacheRead(String key, Map<String, dynamic> data) async {
    bool enabled;
    try {
      enabled = _ref.read(settingsControllerProvider).offlineCacheEnabled;
    } catch (_) {
      enabled = true;
    }
    if (!enabled) return;
    await _cache.ready();
    await _cache.put(key, data);
  }
}

final syncControllerProvider =
    StateNotifierProvider<SyncController, SyncState>((ref) {
  return SyncController(ref);
});
