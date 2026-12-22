import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/breakpoints.dart';
import '../../domain/entities/role.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';
import '../../state/sync_controller.dart';
import '../common/ui_states.dart';

class _Point {
  const _Point(this.label, this.value);
  final String label;
  final double value;
}

/// Real server analytics plus admin-only audit logs, activity and settings.
class AnalyticsScreen extends ConsumerStatefulWidget {
  const AnalyticsScreen({super.key});
  @override
  ConsumerState<AnalyticsScreen> createState() => _AnalyticsScreenState();
}

class _AnalyticsScreenState extends ConsumerState<AnalyticsScreen> {
  ApiClient get _api => ref.read(apiClientProvider);
  late final bool _isAdmin =
      ref.read(authControllerProvider).user?.role == AppRole.admin;

  bool _loading = true, _logsLoading = true, _activityLoading = true;
  bool _settingsLoading = true, _busy = false;
  String? _error, _logsError, _activityError, _settingsError;
  Map<String, dynamic> _dashboard = const {}, _settings = const {};
  List<Map<String, dynamic>> _logs = const [], _activity = const [];
  final Map<String, TextEditingController> _edits = {};

  @override
  void initState() {
    super.initState();
    _loadDashboard();
    if (_isAdmin) {
      _loadAuditLogs();
      _loadActivity();
      _loadSettings();
    }
  }

  @override
  void dispose() {
    for (final c in _edits.values) { c.dispose(); }
    super.dispose();
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _fetch(String path, void Function(Map<String, dynamic>) onData,
      void Function(String) onError, void Function() onDone) async {
    try {
      final response = await _api.get(path);
      if (mounted) onData(response);
    } on Failure catch (e) {
      if (mounted) onError(e.message);
    } catch (_) {
      if (mounted) onError('Could not load $path');
    } finally {
      if (mounted) onDone();
    }
  }

  Future<void> _loadDashboard() => _fetch('/api/v1/analytics/dashboard', (data) {
        setState(() => _dashboard = data);
        try { ref.read(syncControllerProvider.notifier).cacheRead('analytics_dashboard', data); } catch (_) {}
      }, (m) => setState(() => _error = m), () => setState(() => _loading = false));

  Future<void> _loadAuditLogs() => _fetch('/api/v1/analytics/audit-logs',
      (d) => setState(() => _logs = _list(d, 'auditLogs')),
      (m) => setState(() => _logsError = m),
      () => setState(() => _logsLoading = false));

  Future<void> _loadActivity() => _fetch('/api/v1/analytics/activity',
      (d) => setState(() => _activity = _list(d, 'activity')),
      (m) => setState(() => _activityError = m),
      () => setState(() => _activityLoading = false));

  Future<void> _loadSettings() => _fetch('/api/v1/analytics/settings', (d) {
        final raw = d['settings'] ?? d['value'] ?? d;
        if (raw is Map<String, dynamic>) {
          setState(() => _settings = Map<String, dynamic>.from(raw));
          for (final c in _edits.values) { c.dispose(); }
          _edits.clear();
          _settings.forEach((k, v) {
            if (v is! bool) _edits[k] = TextEditingController(text: '$v');
          });
        }
      }, (m) => setState(() => _settingsError = m),
      () => setState(() => _settingsLoading = false));

  Future<void> _saveSetting(String key, dynamic value) async {
    setState(() => _busy = true);
    try {
      await _api.post('/api/v1/analytics/settings', {'key': key, 'value': value});
      if (mounted) { _notify('Setting updated on server'); await _loadSettings(); }
    } on Failure catch (e) { _notify(e.message); }
    catch (_) { _notify('Could not update setting'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.all(context.pagePadding),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionHeader(title: 'Analytics',
            subtitle: 'Institutional metrics and monitoring from the server'),
        Expanded(child: DefaultTabController(
          key: ValueKey(_isAdmin),
          length: _isAdmin ? 4 : 1,
          child: Column(children: [
            TabBar(isScrollable: context.isCompact, tabs: [
              const Tab(text: 'Overview'),
              if (_isAdmin) ...const [
                Tab(text: 'Audit logs'), Tab(text: 'Activity'), Tab(text: 'Settings'),
              ],
            ]),
            Expanded(child: TabBarView(children: [
              _overviewTab(),
              if (_isAdmin) ...[
                _listTab(_logsLoading, _logsError, _logs, 'No audit logs', _loadAuditLogs,
                    (i) => '${i['action'] ?? 'Action'} · ${i['entityType'] ?? 'entity'}',
                    (i) => [i['actorUser'] ?? i['actorUserId'], i['reason'], i['createdAt']]
                        .where((v) => v != null).join(' · ')),
                _listTab(_activityLoading, _activityError, _activity, 'No activity recorded',
                    _loadActivity, (i) => '${i['action'] ?? i['type'] ?? 'Event'}',
                    (i) => [i['user'] ?? i['actorUser'], i['createdAt'] ?? i['timestamp']]
                        .where((v) => v != null).join(' · ')),
                _settingsTab(),
              ],
            ])),
          ]),
        )),
      ]),
    );
  }

  Widget _overviewTab() {
    if (_loading) return const LoadingView(message: 'Loading analytics…');
    if (_error != null) return ErrorView(message: _error!, onRetry: _loadDashboard);
    final metrics = _metrics(_dashboard);
    final bars = _firstPoints(_dashboard, const [
      'attendanceBySubject', 'attendancePercentages', 'subjectAttendance',
      'complaintsByStatus', 'complaintStatusCounts', 'attendance', 'complaints',
    ]);
    final pie = _firstPoints(_dashboard, const [
      'accountStatus', 'accountStatusDistribution', 'usersByStatus', 'statusDistribution',
    ]);
    if (metrics.isEmpty && bars.isEmpty && pie.isEmpty) {
      return const EmptyView(title: 'No analytics available',
          subtitle: 'The server has not returned any measurable data yet.',
          icon: Icons.bar_chart);
    }
    final cols = context.screenSize == ScreenSize.compact ? 2
        : (context.screenSize == ScreenSize.medium ? 3 : 4);
    return RefreshIndicator(onRefresh: _loadDashboard,
      child: ListView(physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(bottom: 24), children: [
        if (metrics.isNotEmpty) GridView.builder(
          shrinkWrap: true, physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols, crossAxisSpacing: 12, mainAxisSpacing: 12,
              childAspectRatio: 1.45),
          itemCount: metrics.length,
          itemBuilder: (_, i) => MetricCard(label: metrics[i].key,
              value: _fmt(metrics[i].value), icon: Icons.analytics_outlined)),
        if (bars.isNotEmpty) _chartCard('Counts by category',
            SizedBox(height: 240, child: _barChart(bars))),
        if (pie.isNotEmpty) _chartCard('Account status distribution', Column(
          crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(height: 220, child: _pieChart(pie)),
            const SizedBox(height: 12), _legend(pie),
          ])),
      ]));
  }

  Widget _chartCard(String title, Widget child) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 12), child,
      ]))));

  Widget _listTab(bool loading, String? error, List<Map<String, dynamic>> items,
      String emptyTitle, VoidCallback retry, String Function(Map<String, dynamic>) title,
      String Function(Map<String, dynamic>) subtitle) {
    if (loading) return const LoadingView();
    if (error != null) return ErrorView(message: error!, onRetry: retry);
    if (items.isEmpty) return EmptyView(title: emptyTitle, subtitle: 'No records returned.');
    return RefreshIndicator(onRefresh: () async => retry(),
      child: ListView.separated(physics: const AlwaysScrollableScrollPhysics(),
        itemCount: items.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) => Card(child: ListTile(
          title: Text(title(items[i])), subtitle: Text(subtitle(items[i]))))));
  }

  Widget _settingsTab() {
    if (_settingsLoading) return const LoadingView();
    if (_settingsError != null) {
      return ErrorView(message: _settingsError!, onRetry: _loadSettings);
    }
    if (_settings.isEmpty) {
      return const EmptyView(title: 'No system settings',
          subtitle: 'No configurable settings were returned.');
    }
    final entries = _settings.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return RefreshIndicator(onRefresh: _loadSettings,
      child: ListView.separated(physics: const AlwaysScrollableScrollPhysics(),
        itemCount: entries.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (_, i) {
          final entry = entries[i], v = entry.value, c = _edits[entry.key];
          if (v is bool) {
            return SwitchListTile(title: Text(_label(entry.key)), value: v,
                onChanged: _busy ? null : (next) => _saveSetting(entry.key, next));
          }
          return Card(child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
            Expanded(child: TextField(controller: c,
                decoration: InputDecoration(labelText: _label(entry.key), isDense: true))),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _busy || c == null ? null
                  : () => _saveSetting(entry.key, _parseLike(v, c.text)),
              child: Text(v is num ? 'Save' : 'Update')),
          ])));
        }));
  }

  Widget _barChart(List<_Point> points) {
    final color = Theme.of(context).colorScheme.primary;
    final maxY = points.map((p) => p.value).reduce((a, b) => a > b ? a : b);
    return BarChart(BarChartData(
      alignment: BarChartAlignment.spaceAround,
      maxY: maxY <= 0 ? 1 : maxY * 1.2,
      barTouchData: BarTouchData(enabled: false),
      gridData: const FlGridData(show: true),
      borderData: FlBorderData(show: false),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
        leftTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: true, reservedSize: 34)),
        bottomTitles: AxisTitles(sideTitles: SideTitles(
          showTitles: true, reservedSize: 36,
          getTitlesWidget: (v, meta) {
            final i = v.toInt();
            if (i < 0 || i >= points.length) return const SizedBox.shrink();
            final label = points[i].label;
            return Padding(padding: const EdgeInsets.only(top: 6), child: Text(
              label.length > 9 ? '${label.substring(0, 8)}…' : label,
              style: Theme.of(context).textTheme.labelSmall,
              textAlign: TextAlign.center));
          })),
      ),
      barGroups: [for (var i = 0; i < points.length; i++) BarChartGroupData(
        x: i, barRods: [BarChartRodData(toY: points[i].value, color: color,
          width: 18, borderRadius: BorderRadius.circular(4))])],
    ));
  }

  List<Color> get _palette {
    final c = Theme.of(context).colorScheme;
    return [c.primary, c.secondary, c.tertiary, c.error, c.outline];
  }

  Widget _pieChart(List<_Point> points) {
    final titleColor = Theme.of(context).colorScheme.onPrimary;
    final palette = _palette;
    return PieChart(PieChartData(centerSpaceRadius: 42, sections: [
      for (var i = 0; i < points.length; i++) PieChartSectionData(
        value: points[i].value, title: _fmt(points[i].value),
        color: palette[i % palette.length], radius: 62,
        titleStyle: TextStyle(color: titleColor, fontWeight: FontWeight.bold)),
    ]));
  }

  Widget _legend(List<_Point> points) {
    final palette = _palette;
    return Wrap(spacing: 12, runSpacing: 6, children: [
      for (var i = 0; i < points.length; i++) Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(palette[i % palette.length], size: 10), const SizedBox(width: 5),
        Text('${points[i].label} · ${_fmt(points[i].value)}',
            style: Theme.of(context).textTheme.bodySmall),
      ]),
    ]);
  }

  static List<Map<String, dynamic>> _list(Map<String, dynamic> d, String key) {
    final raw = d[key] ?? d['items'] ?? d['value'];
    return raw is List ? raw.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
  }

  static List<MapEntry<String, double>> _metrics(Map<String, dynamic> raw) {
    final out = <MapEntry<String, double>>[];
    void collect(Map<String, dynamic> map) => map.forEach((k, v) {
      if (v is num &&
          !RegExp(r'(at$|timestamp|epoch|requestId|version)', caseSensitive: false)
              .hasMatch(k)) {
        out.add(MapEntry(_label(k), v.toDouble()));
      }
    });
    collect(raw);
    for (final key in const ['counts', 'summary', 'totals', 'metrics']) {
      final nested = raw[key];
      if (nested is Map<String, dynamic>) collect(nested);
    }
    return out;
  }

  static List<_Point> _points(Object? raw) {
    if (raw is Map<String, dynamic>) {
      return raw.entries.where((e) => e.value is num && (e.value as num) > 0)
          .map((e) => _Point(_label(e.key), (e.value as num).toDouble())).toList();
    }
    if (raw is List) {
      return raw.whereType<Map<String, dynamic>>().map((e) {
        final l = (e['label'] ?? e['name'] ?? e['status'] ?? e['eventType'] ??
            e['key'] ?? 'Other').toString();
        final v = e['value'] ?? e['count'] ?? e['percentage'] ?? e['total'] ?? e['percent'];
        return _Point(_label(l), v is num ? v.toDouble() : 0);
      }).where((p) => p.value > 0).toList();
    }
    return const [];
  }

  static List<_Point> _firstPoints(Map<String, dynamic> raw, List<String> keys) {
    for (final key in keys) {
      final p = _points(raw[key]);
      if (p.isNotEmpty) return p;
    }
    return const [];
  }

  static String _label(String key) => key
      .replaceAllMapped(RegExp(r'([a-z])([A-Z])'), (m) => '${m[1]} ${m[2]}')
      .replaceAll('_', ' ').toLowerCase().split(' ')
      .map((w) => w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}').join(' ');

  static String _fmt(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  static dynamic _parseLike(dynamic original, String text) {
    if (original is bool) return text.trim().toLowerCase() == 'true';
    if (original is int) return int.tryParse(text.trim()) ?? original;
    if (original is double) return double.tryParse(text.trim()) ?? original;
    return text.trim();
  }
}
