import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Guards the offline store against credentials and signed QR material.
abstract final class CachePolicy {
  static final RegExp _sensitiveKey = RegExp(
    r'(password|passwd|secret|credential|authorization|jwt|'
    r'access[_-]?token|refresh[_-]?token|qr[_-]?(token|code|payload|data)|'
    r'signed[_-]?token|nonce|private[_-]?key)',
    caseSensitive: false,
  );

  static bool isSensitive(Object? value) {
    if (value is Map) {
      for (final entry in value.entries) {
        if (entry.key is String && _sensitiveKey.hasMatch(entry.key as String)) {
          return true;
        }
        if (isSensitive(entry.value)) return true;
      }
    } else if (value is Iterable) {
      for (final item in value) {
        if (isSensitive(item)) return true;
      }
    }
    return false;
  }
}

/// JSON read-cache with TTL plus a FIFO queue for unsynced write actions.
/// Entries are scoped by endpoint key and user id. Only non-sensitive academic
/// read data and metadata may be stored.
abstract class OfflineCache {
  String? get userId;

  /// Ensures persisted state has been hydrated before use.
  Future<void> ready();

  Future<void> put(String key, Map<String, dynamic> data);

  /// Returns cached data when present and newer than [maxAge]; otherwise null.
  Future<Map<String, dynamic>?> get(
    String key, {
    Duration maxAge = const Duration(hours: 12),
  });

  Future<void> remove(String key);

  Future<void> clear();

  Future<List<Map<String, dynamic>>> pendingQueue();

  Future<void> enqueue(String endpoint, Map<String, dynamic> payload);

  /// Removes and returns the oldest queued action, or null when empty.
  Future<Map<String, dynamic>?> dequeue();
}

/// SharedPreferences-backed implementation. Keeps an in-memory mirror so
/// synchronous state readers can safely access pending queue counts.
class SharedPrefsOfflineCache implements OfflineCache {
  SharedPrefsOfflineCache({SharedPreferences? prefs, this.userId})
      : _prefs = prefs;

  SharedPreferences? _prefs;
  @override
  final String? userId;

  final Map<String, String> _entries = <String, String>{};
  final List<Map<String, dynamic>> _queue = <Map<String, dynamic>>[];
  Future<void>? _loading;

  String get _scope => userId ?? 'shared';
  String get _entryPrefix => 'siot_offline_cache_${_scope}_';
  String get _queueKey => 'siot_offline_queue_$_scope';

  Future<SharedPreferences> get _store async =>
      _prefs ??= await SharedPreferences.getInstance();

  @override
  Future<void> ready() => _loading ??= _load();

  Future<void> _load() async {
    final prefs = await _store;
    final keys = prefs.getKeys();
    for (final key in keys) {
      if (key.startsWith(_entryPrefix)) {
        final raw = prefs.getString(key);
        if (raw != null) _entries[key.substring(_entryPrefix.length)] = raw;
      }
    }
    final rawQueue = prefs.getString(_queueKey);
    if (rawQueue != null) {
      try {
        final decoded = jsonDecode(rawQueue) as List<dynamic>;
        _queue
          ..clear()
          ..addAll(decoded.cast<Map<String, dynamic>>());
      } catch (_) {
        await prefs.remove(_queueKey);
      }
    }
  }

  @override
  Future<void> put(String key, Map<String, dynamic> data) async {
    await ready();
    if (CachePolicy.isSensitive(data)) return;
    final encoded = jsonEncode(<String, dynamic>{
      'cachedAt': DateTime.now().millisecondsSinceEpoch,
      'data': data,
    });
    _entries[key] = encoded;
    await (await _store).setString('$_entryPrefix$key', encoded);
  }

  @override
  Future<Map<String, dynamic>?> get(
    String key, {
    Duration maxAge = const Duration(hours: 12),
  }) async {
    await ready();
    final raw = _entries[key];
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final cachedAt = (decoded['cachedAt'] as num?)?.toInt();
      if (cachedAt == null) {
        await remove(key);
        return null;
      }
      final age = DateTime.now().millisecondsSinceEpoch - cachedAt;
      if (age < 0 || age > maxAge.inMilliseconds) {
        await remove(key);
        return null;
      }
      final data = decoded['data'];
      if (data is Map<String, dynamic>) return data;
      if (data is Map) return Map<String, dynamic>.from(data);
      await remove(key);
      return null;
    } catch (_) {
      await remove(key);
      return null;
    }
  }

  @override
  Future<void> remove(String key) async {
    await ready();
    _entries.remove(key);
    await (await _store).remove('$_entryPrefix$key');
  }

  @override
  Future<void> clear() async {
    await ready();
    final prefs = await _store;
    for (final key in _entries.keys.toList()) {
      await prefs.remove('$_entryPrefix$key');
    }
    _entries.clear();
    _queue.clear();
    await prefs.remove(_queueKey);
  }

  @override
  Future<List<Map<String, dynamic>>> pendingQueue() async {
    await ready();
    return List<Map<String, dynamic>>.unmodifiable(
      _queue.map((item) => Map<String, dynamic>.from(item)),
    );
  }

  @override
  Future<void> enqueue(String endpoint, Map<String, dynamic> payload) async {
    await ready();
    if (CachePolicy.isSensitive(payload)) return;
    _queue.add(<String, dynamic>{
      'endpoint': endpoint,
      'payload': payload,
      'queuedAt': DateTime.now().millisecondsSinceEpoch,
    });
    await _persistQueue();
  }

  @override
  Future<Map<String, dynamic>?> dequeue() async {
    await ready();
    if (_queue.isEmpty) return null;
    final item = _queue.removeAt(0);
    await _persistQueue();
    return item;
  }

  Future<void> _persistQueue() =>
      _prefs.setString(_queueKey, jsonEncode(_queue));
}

/// Deterministic in-memory cache for widget and unit tests.
class InMemoryOfflineCache implements OfflineCache {
  InMemoryOfflineCache({this.userId});

  @override
  final String? userId;

  final Map<String, Map<String, dynamic>> _entries =
      <String, Map<String, dynamic>>{};
  final List<Map<String, dynamic>> _queue = <Map<String, dynamic>>[];

  @override
  Future<void> ready() async {}

  @override
  Future<void> put(String key, Map<String, dynamic> data) async {
    if (CachePolicy.isSensitive(data)) return;
    _entries[key] = <String, dynamic>{
      'cachedAt': DateTime.now().millisecondsSinceEpoch,
      'data': Map<String, dynamic>.from(data),
    };
  }

  @override
  Future<Map<String, dynamic>?> get(
    String key, {
    Duration maxAge = const Duration(hours: 12),
  }) async {
    final entry = _entries[key];
    if (entry == null) return null;
    final cachedAt = (entry['cachedAt'] as num?)?.toInt();
    if (cachedAt == null) {
      _entries.remove(key);
      return null;
    }
    final age = DateTime.now().millisecondsSinceEpoch - cachedAt;
    if (age < 0 || age > maxAge.inMilliseconds) {
      _entries.remove(key);
      return null;
    }
    final data = entry['data'];
    return data is Map<String, dynamic> ? Map<String, dynamic>.from(data) : null;
  }

  @override
  Future<void> remove(String key) async => _entries.remove(key);

  @override
  Future<void> clear() async {
    _entries.clear();
    _queue.clear();
  }

  @override
  Future<List<Map<String, dynamic>>> pendingQueue() async =>
      List<Map<String, dynamic>>.unmodifiable(
        _queue.map((item) => Map<String, dynamic>.from(item)),
      );

  @override
  Future<void> enqueue(String endpoint, Map<String, dynamic> payload) async {
    if (CachePolicy.isSensitive(payload)) return;
    _queue.add(<String, dynamic>{
      'endpoint': endpoint,
      'payload': Map<String, dynamic>.from(payload),
      'queuedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Future<Map<String, dynamic>?> dequeue() async =>
      _queue.isEmpty ? null : _queue.removeAt(0);
}
