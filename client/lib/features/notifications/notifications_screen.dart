import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/breakpoints.dart';
import '../../data/models/campus_models.dart';
import '../../state/providers.dart';
import '../../state/sync_controller.dart';
import '../common/ui_states.dart';

/// Real notifications inbox with read actions, event-type filters,
/// preferences and pull-to-refresh.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  ApiClient get _api => ref.read(apiClientProvider);

  bool _loading = true;
  String? _error;
  bool _busy = false;
  bool _unreadOnly = false;
  String _eventType = 'all';
  int _unreadCount = 0;
  List<AppNotificationModel> _items = const [];
  Map<String, bool> _preferences = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await _api.get(
        '/api/v1/notifications',
        {'unreadOnly': _unreadOnly.toString()},
      );
      final raw = response['items'] ??
          response['notifications'] ??
          response['value'];
      final items = raw is List
          ? raw
              .whereType<Map<String, dynamic>>()
              .map(AppNotificationModel.fromJson)
              .toList()
          : <AppNotificationModel>[];
      final reportedUnread =
          (response['unreadCount'] ?? response['unread']) as num?;
      if (!mounted) return;
      setState(() {
        _items = items;
        _unreadCount = reportedUnread?.toInt() ??
            items.where((n) => !n.isRead).length;
      });
      try {
        await ref
            .read(syncControllerProvider.notifier)
            .cacheRead('notifications', response);
      } catch (_) {
        // Cache is optional; never mask a successful read.
      }
      await _loadPreferences();
    } on Failure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load notifications');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _loadPreferences() async {
    try {
      final response = await _api.get('/api/v1/notifications/preferences');
      final raw = response['preferences'] ?? response['value'] ?? response;
      final parsed = <String, bool>{};
      if (raw is Map) {
        raw.forEach((key, value) {
          if (key is String && value is bool) parsed[key] = value;
        });
      } else if (raw is List) {
        for (final entry in raw.whereType<Map<String, dynamic>>()) {
          final type = entry['eventType'] as String?;
          final enabled = entry['enabled'] as bool?;
          if (type != null && enabled != null) parsed[type] = enabled;
        }
      }
      if (mounted) setState(() => _preferences = parsed);
    } on Failure catch (e) {
      if (mounted) _notify(e.message);
    } catch (_) {
      if (mounted) _notify('Could not load notification preferences');
    }
  }

  Future<void> _markRead(String id) async {
    setState(() => _busy = true);
    try {
      await _api.post('/api/v1/notifications/$id/read', const <String, dynamic>{});
      if (mounted) await _load();
    } on Failure catch (e) {
      if (mounted) _notify(e.message);
    } catch (_) {
      if (mounted) _notify('Could not mark notification as read');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markAllRead() async {
    setState(() => _busy = true);
    try {
      await _api.post('/api/v1/notifications/read-all', const <String, dynamic>{});
      if (mounted) await _load();
    } on Failure catch (e) {
      if (mounted) _notify(e.message);
    } catch (_) {
      if (mounted) _notify('Could not mark all notifications as read');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _togglePreference(String eventType, bool enabled) async {
    setState(() => _busy = true);
    try {
      await _api.post('/api/v1/notifications/preferences', <String, dynamic>{
        'eventType': eventType,
        'enabled': enabled,
      });
      if (mounted) await _loadPreferences();
    } on Failure catch (e) {
      if (mounted) _notify(e.message);
    } catch (_) {
      if (mounted) _notify('Could not update preferences');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final eventTypes = _items.map((n) => n.eventType).toSet()..remove('');
    final sortedTypes = eventTypes.toList()..sort();
    final activeType = _eventType == 'all' || sortedTypes.contains(_eventType)
        ? _eventType
        : 'all';
    final visible = activeType == 'all'
        ? _items
        : _items.where((n) => n.eventType == activeType).toList();

    return Padding(
      padding: EdgeInsets.all(context.pagePadding),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            title: 'Notifications',
            subtitle: 'Server-scoped alerts and preferences',
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_unreadCount > 0)
                  Chip(
                    label: Text('$_unreadCount unread'),
                    backgroundColor: scheme.primaryContainer,
                    visualDensity: VisualDensity.compact,
                  ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: _busy || _unreadCount == 0 ? null : _markAllRead,
                  icon: const Icon(Icons.done_all),
                  label: const Text('Mark all read'),
                ),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            children: [
              FilterChip(
                label: const Text('Unread only'),
                selected: _unreadOnly,
                onSelected: (value) =>
                    setState(() => _unreadOnly = value),
              ),
              FilterChip(
                label: const Text('All types'),
                selected: activeType == 'all',
                onSelected: (_) => setState(() => _eventType = 'all'),
              ),
              for (final type in sortedTypes)
                FilterChip(
                  label: Text(type),
                  selected: activeType == type,
                  onSelected: (_) => setState(() => _eventType = type),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _loading
                ? const LoadingView(message: 'Loading notifications…')
                : _error != null
                    ? ErrorView(message: _error!, onRetry: _load)
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: visible.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                children: const [
                                  SizedBox(height: 120),
                                  EmptyView(
                                    title: 'No notifications',
                                    subtitle:
                                        'Nothing matches the current filter.',
                                    icon: Icons.notifications_none,
                                  ),
                                ],
                              )
                            : ListView.separated(
                                physics: const AlwaysScrollableScrollPhysics(),
                                itemCount: visible.length,
                                separatorBuilder: (_, __) =>
                                    const SizedBox(height: 10),
                                itemBuilder: (_, i) =>
                                    _NotificationCard(visible[i], _busy, _markRead),
                              ),
                      ),
          ),
          const SizedBox(height: 12),
          _PreferencesCard(
            preferences: _preferences,
            busy: _busy,
            onToggle: _togglePreference,
          ),
        ],
      ),
    );
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard(this.item, this.busy, this.onRead);

  final AppNotificationModel item;
  final bool busy;
  final ValueChanged<String> onRead;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      color: item.isRead ? null : scheme.primaryContainer.withOpacity(0.35),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  item.isRead
                      ? Icons.notifications_none
                      : Icons.notifications_active_outlined,
                  size: 18,
                  color: scheme.secondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(item.title,
                      style: Theme.of(context).textTheme.titleMedium),
                ),
                if (!item.isRead)
                  TextButton(
                    onPressed: busy ? null : () => onRead(item.id),
                    child: const Text('Mark read'),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(item.body, style: Theme.of(context).textTheme.bodyMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 10,
              children: [
                Text(item.eventType,
                    style: Theme.of(context).textTheme.labelSmall),
                Text(item.createdAt,
                    style: Theme.of(context).textTheme.labelSmall),
                if (item.isRead) const Text('Read', style: TextStyle(fontSize: 11)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PreferencesCard extends StatelessWidget {
  const _PreferencesCard({
    required this.preferences,
    required this.busy,
    required this.onToggle,
  });

  final Map<String, bool> preferences;
  final bool busy;
  final void Function(String, bool) onToggle;

  @override
  Widget build(BuildContext context) {
    final entries = preferences.entries.toList()..sort((a, b) => a.key.compareTo(b.key));
    return Card(
      child: ExpansionTile(
        title: const Text('Notification preferences'),
        subtitle: Text(entries.isEmpty
            ? 'No preferences returned by the server'
            : '${entries.length} event types configurable'),
        children: entries.isEmpty
            ? const [
                Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Preferences are managed by the server.'),
                ),
              ]
            : entries
                .map((entry) => SwitchListTile(
                      title: Text(entry.key),
                      value: entry.value,
                      onChanged: busy
                          ? null
                          : (value) => onToggle(entry.key, value),
                    ))
                .toList(),
      ),
    );
  }
}
