import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/breakpoints.dart';
import '../../core/validation/input_validators.dart';
import '../../data/models/academic_models.dart';
import '../../data/models/campus_models.dart';
import '../../domain/entities/department.dart';
import '../../domain/entities/role.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';
import '../common/ui_states.dart';

String _s(Object? v) => v?.toString() ?? '';
int _i(Object? v) => v is num ? v.toInt() : int.tryParse(_s(v)) ?? 0;
double? _d(Object? v) => v is num ? v.toDouble() : double.tryParse(_s(v));

List<Map<String, dynamic>> _itemsOf(Map<String, dynamic> d) {
  for (final k in const ['items', 'sessions', 'records', 'subjects', 'classes', 'value']) {
    final v = d[k];
    if (v is List<dynamic>) return v.whereType<Map<String, dynamic>>().toList();
  }
  return <Map<String, dynamic>>[];
}

Map<String, dynamic> _sess(Map<String, dynamic> j) => <String, dynamic>{
  'id': _s(j['id']), 'departmentId': _s(j['departmentId'] ?? j['department_id']), 'subjectId': _s(j['subjectId'] ?? j['subject_id']),
  'classId': _s(j['classId'] ?? j['class_id']), 'sessionDate': _s(j['sessionDate'] ?? j['session_date']),
  'startsAt': _s(j['startsAt'] ?? j['starts_at']), 'expiresAt': _s(j['expiresAt'] ?? j['expires_at']), 'status': _s(j['status']),
  'validitySeconds': _i(j['validitySeconds'] ?? j['validity_seconds']), 'qrToken': j['qrToken'] ?? j['qr_token'],
  'subjectName': j['subjectName'] ?? j['subject_name'], 'className': j['className'] ?? j['class_name'],
  'presentCount': _i(j['presentCount'] ?? j['present_count']), 'totalEligible': _i(j['totalEligible'] ?? j['total_eligible']),
};

Map<String, dynamic> _rec(Map<String, dynamic> j) => <String, dynamic>{
  'id': _s(j['id']), 'sessionId': _s(j['sessionId'] ?? j['session_id']), 'studentUserId': _s(j['studentUserId'] ?? j['student_user_id']),
  'status': _s(j['status']), 'markedAt': _s(j['markedAt'] ?? j['marked_at']), 'studentName': j['studentName'] ?? j['student_name'],
  'subjectName': j['subjectName'] ?? j['subject_name'], 'date': j['date'], 'percentage': _d(j['percentage']),
};

Map<String, dynamic> _acad(Map<String, dynamic> j) => <String, dynamic>{
  'id': _s(j['id']), 'departmentId': _s(j['departmentId'] ?? j['department_id']),
  'semesterId': _s(j['semesterId'] ?? j['semester_id']), 'code': _s(j['code']), 'name': _s(j['name']),
};

/// ApiClient exposes get/post only; PATCH shares its base URL, token and error mapping.
Future<Map<String, dynamic>> _patch(ApiClient api, String id, Map<String, dynamic> body) async {
  final h = <String, String>{'Content-Type': 'application/json', 'Accept': 'application/json'};
  final token = await api.tokenProvider?.call();
  if (token != null && token.isNotEmpty) h['Authorization'] = 'Bearer $token';
  http.Response response;
  try {
    response = await http.patch(Uri.parse('${api.baseUrl}/api/v1/attendance/records/$id'),
      headers: h, body: jsonEncode(body)).timeout(ApiClient.timeout);
  } on SocketException { throw const OfflineFailure(); }
  on http.ClientException catch (e) { throw OfflineFailure('Could not reach the server: ${e.message}'); }
  Map<String, dynamic> decoded;
  try { decoded = jsonDecode(response.body) as Map<String, dynamic>; }
  catch (_) { throw ServerFailure('Unexpected server response', statusCode: response.statusCode); }
  if (response.statusCode >= 200 && response.statusCode < 300) {
    final data = decoded['data'];
    return data is Map<String, dynamic> ? data : <String, dynamic>{'value': data};
  }
  final err = decoded['error'] as Map<String, dynamic>?;
  final code = err?['code'] as String?, msg = err?['message'] as String? ?? 'Request failed (${response.statusCode})';
  if (response.statusCode == 401) throw AuthFailure(msg, code: code);
  if (response.statusCode == 403) throw PermissionFailure(msg, code: code);
  if (response.statusCode == 400 || response.statusCode == 422) throw ValidationFailure(msg, code: code);
  throw ServerFailure(msg, code: code, statusCode: response.statusCode);
}

/// Role-aware QR attendance: sessions/QR for faculty, scanning/records for students,
/// and audited corrections for admins.
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key});
  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  final _formKey = GlobalKey<FormState>();
  final _date = TextEditingController(text: DateTime.now().toIso8601String().substring(0, 10));
  List<AttendanceSessionModel> _sessions = <AttendanceSessionModel>[];
  List<AttendanceRecordModel> _records = <AttendanceRecordModel>[];
  List<Map<String, dynamic>> _report = <Map<String, dynamic>>[];
  List<SubjectModel> _subjects = <SubjectModel>[];
  List<ClassModel> _classes = <ClassModel>[];
  String? _subjectId, _classId, _qrToken, _expiresAt;
  AttendanceSessionModel? _qrSession;
  AttendanceRecordModel? _failedCorrection;
  int _validity = 60, _secondsLeft = 0, _tabIndex = 0;
  bool _loading = false, _submitting = false, _showCreate = false, _optionsLoading = false;
  String? _error, _formError, _scanError, _scanMessage, _feedback, _actionError;
  Timer? _timer;

  @override
  void initState() { super.initState(); WidgetsBinding.instance.addPostFrameCallback((_) => _load()); }
  @override
  void dispose() { _timer?.cancel(); _date.dispose(); super.dispose(); }

  List<String> _tabs(AppRole r) => switch (r) {
    AppRole.student => const ['scan', 'records', 'report'], AppRole.admin => const ['sessions', 'qr', 'records', 'report'],
    _ => const ['sessions', 'qr', 'report'],
  };
  String _label(String t) => const {'scan': 'Scan QR', 'sessions': 'Sessions', 'qr': 'Live QR',
    'records': 'Records', 'report': 'Report'}[t] ?? t;
  IconData _icon(String t) => switch (t) {
    'scan' => Icons.qr_code_scanner, 'sessions' => Icons.event_available, 'qr' => Icons.qr_code,
    'records' => Icons.fact_check_outlined, _ => Icons.bar_chart_outlined,
  };

  void _countdown(String? expiresAt) {
    _timer?.cancel();
    final expiry = DateTime.tryParse(expiresAt ?? '');
    if (expiry == null) { if (mounted) setState(() => _secondsLeft = 0); return; }
    int left() => expiry.difference(DateTime.now()).inSeconds.clamp(0, 86400);
    if (mounted) setState(() => _secondsLeft = left());
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) { _timer?.cancel(); return; }
      setState(() => _secondsLeft = left());
      if (_secondsLeft <= 0) _timer?.cancel();
    });
  }

  Future<void> _load() async {
    final user = ref.read(authControllerProvider).user;
    if (user == null) return;
    final tabs = _tabs(user.role), tab = tabs[_tabIndex.clamp(0, tabs.length - 1)];
    setState(() { _loading = true; _error = null; });
    try {
      final api = ref.read(apiClientProvider);
      switch (tab) {
        case 'sessions':
          final d = await api.get('/api/v1/attendance/sessions');
          if (mounted) setState(() => _sessions = _itemsOf(d).map((j) => AttendanceSessionModel.fromJson(_sess(j))).toList());
        case 'records':
          final d = await api.get('/api/v1/attendance/records');
          if (mounted) setState(() => _records = _itemsOf(d).map((j) => AttendanceRecordModel.fromJson(_rec(j))).toList());
        case 'report':
          final d = await api.get('/api/v1/attendance/report');
          if (mounted) setState(() => _report = _itemsOf(d));
        case 'qr':
          final s = _qrSession;
          if (s != null && (s.qrToken == null || s.expiresAt.isEmpty)) await _refreshQr(s);
        default: break;
      }
    } on Failure catch (e) { if (mounted) setState(() => _error = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _error = 'Could not load $tab: $e'); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _openCreate() async {
    setState(() { _optionsLoading = true; _formError = null; });
    try {
      final api = ref.read(apiClientProvider);
      final r = await Future.wait(<Future<Map<String, dynamic>>>[
        api.get('/api/v1/academic/subjects'), api.get('/api/v1/academic/classes')]);
      if (!mounted) return;
      setState(() {
        _subjects = _itemsOf(r[0]).map((j) => SubjectModel.fromJson(_acad(j))).toList();
        _classes = _itemsOf(r[1]).map((j) => ClassModel.fromJson(_acad(j))).toList();
        _subjectId ??= _subjects.isEmpty ? null : _subjects.first.id;
        _classId ??= _classes.isEmpty ? null : _classes.first.id;
        _showCreate = true;
      });
    } on Failure catch (e) { if (mounted) setState(() => _formError = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _formError = 'Could not load options: $e'); }
    finally { if (mounted) setState(() => _optionsLoading = false); }
  }

  Future<void> _createSession() async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    if (_subjectId == null || _classId == null) { setState(() => _formError = 'Subject and class are required.'); return; }
    setState(() { _submitting = true; _formError = null; });
    try {
      final d = await ref.read(apiClientProvider).post('/api/v1/attendance/sessions', <String, dynamic>{
        'subjectId': _subjectId, 'classId': _classId, 'sessionDate': _date.text.trim(), 'validitySeconds': _validity});
      if (!mounted) return;
      final c = AttendanceSessionModel.fromJson(_sess((d['session'] as Map<String, dynamic>?) ?? d));
      setState(() { _showCreate = false; _qrSession = c; _qrToken = c.qrToken; _expiresAt = c.expiresAt; });
      _countdown(c.expiresAt);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text((d['message'] as String?) ?? 'Session created.')));
      _tabIndex = 1;
      await _load();
    } on Failure catch (e) { if (mounted) setState(() => _formError = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _formError = 'Could not create session: $e'); }
    finally { if (mounted) setState(() => _submitting = false); }
  }

  Future<void> _refreshQr(AttendanceSessionModel s) async {
    setState(() { _submitting = true; _formError = null; });
    try {
      final d = await ref.read(apiClientProvider).get('/api/v1/attendance/sessions/${s.id}/qr');
      final token = _s(d['qrToken'] ?? d['token']), expiry = _s(d['expiresAt'] ?? d['expires_at']);
      if (!mounted) return;
      setState(() { _qrToken = token; _expiresAt = expiry;
        _qrSession = AttendanceSessionModel(id: s.id, departmentId: s.departmentId,
          subjectId: s.subjectId, classId: s.classId, sessionDate: s.sessionDate, startsAt: s.startsAt,
          expiresAt: expiry.isEmpty ? s.expiresAt : expiry, status: s.status, validitySeconds: s.validitySeconds,
          subjectName: s.subjectName, className: s.className, qrToken: token,
          presentCount: s.presentCount, totalEligible: s.totalEligible); });
      _countdown(_expiresAt);
    } on Failure catch (e) { if (mounted) setState(() => _formError = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _formError = 'Could not refresh QR: $e'); }
    finally { if (mounted) setState(() => _submitting = false); }
  }

  Future<void> _showQr(AttendanceSessionModel s) async {
    setState(() { _qrSession = s; _qrToken = s.qrToken; _expiresAt = s.expiresAt; _formError = null; _tabIndex = 1; });
    if (s.qrToken == null || s.qrToken!.isEmpty) await _refreshQr(s); else _countdown(s.expiresAt);
  }

  Future<void> _submitScan(String raw) async {
    setState(() { _submitting = true; _scanError = null; _scanMessage = null; });
    try {
      final d = await ref.read(apiClientProvider).post('/api/v1/attendance/scan', <String, dynamic>{'qrToken': raw});
      if (!mounted) return;
      setState(() => _scanMessage = (d['message'] as String?) ?? 'Attendance recorded.');
      await _load();
    } on Failure catch (e) { if (mounted) setState(() => _scanError = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _scanError = 'Scan failed: $e'); }
    finally { if (mounted) setState(() => _submitting = false); }
  }

  Future<void> _openScanner() async {
    final controller = MobileScannerController();
    var handled = false;
    await showDialog<void>(context: context, builder: (dc) => Dialog(child: Column(mainAxisSize: MainAxisSize.min, children: [
      Padding(padding: const EdgeInsets.all(16), child: Text('Scan attendance QR', style: Theme.of(dc).textTheme.titleLarge)),
      SizedBox(height: 360, width: double.maxFinite, child: MobileScanner(controller: controller,
        onDetect: (capture) async {
          if (handled || capture.barcodes.isEmpty) return;
          final raw = capture.barcodes.first.raw;
          if (raw == null || raw.isEmpty) return;
          handled = true; await controller.stop();
          if (!dc.mounted) return;
          Navigator.of(dc).pop();
          if (mounted) await _submitScan(raw);
        },
        errorBuilder: (ctx, MobileScannerException error, Widget? child) => ErrorView(
          message: error.errorCode == MobileScannerErrorCode.permissionDenied
            ? 'Camera permission denied. Enable camera access in device settings, then retry.'
            : 'Camera unavailable (${error.errorCode.name}). Check device permissions and retry.',
          onRetry: () async {
            try { await controller.start(); }
            on MobileScannerException catch (e) {
              if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('Camera error: ${e.errorCode.name}')));
            }
          }))),
      TextButton(onPressed: () => Navigator.of(dc).pop(), child: const Text('Close scanner')),
    ])));
    await controller.dispose();
  }

  Future<void> _correctRecord(AttendanceRecordModel r) async {
    final reason = TextEditingController(), formKey = GlobalKey<FormState>();
    var status = r.status;
    String? reasonText;
    final ok = await showDialog<bool>(context: context, builder: (dc) => AlertDialog(
      title: Text('Correct ${r.studentName ?? r.studentUserId}'),
      content: Form(key: formKey, child: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButtonFormField<String>(
          value: const ['present', 'absent', 'late'].contains(status) ? status : 'present',
          decoration: const InputDecoration(labelText: 'Status'),
          items: const [DropdownMenuItem(value: 'present', child: Text('Present')),
            DropdownMenuItem(value: 'absent', child: Text('Absent')), DropdownMenuItem(value: 'late', child: Text('Late'))],
          onChanged: (v) => status = v ?? status),
        const SizedBox(height: 12),
        TextFormField(controller: reason, maxLines: 3,
          decoration: const InputDecoration(labelText: 'Mandatory reason', border: OutlineInputBorder()),
          validator: (v) => InputValidators.required(v, 'Reason', min: 5, max: 500)),
      ])),
      actions: [
        TextButton(onPressed: () => Navigator.of(dc).pop(false), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          if (!(formKey.currentState?.validate() ?? false)) return;
          reasonText = reason.text.trim(); Navigator.of(dc).pop(true);
        }, child: const Text('Save correction')),
      ]));
    reason.dispose();
    if (ok != true || reasonText == null || !mounted) return;
    setState(() { _submitting = true; _actionError = null; _feedback = null; _failedCorrection = r; });
    try {
      final d = await _patch(ref.read(apiClientProvider), r.id, <String, dynamic>{'status': status, 'reason': reasonText});
      if (!mounted) return;
      setState(() => _feedback = (d['message'] as String?) ?? 'Correction saved.');
      await _load();
      if (mounted) setState(() => _failedCorrection = null);
    } on Failure catch (e) { if (mounted) setState(() => _actionError = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _actionError = 'Correction failed: $e'); }
    finally { if (mounted) setState(() => _submitting = false); }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authControllerProvider).user;
    if (user == null) return const LoadingView(message: 'Restoring session…');
    final tabs = _tabs(user.role), index = _tabIndex.clamp(0, tabs.length - 1), tab = tabs[index];
    return Padding(padding: EdgeInsets.all(context.pagePadding),
      child: context.constrainedContent(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionHeader(title: 'Attendance', subtitle: '${_label(tab)} · ${user.role.label}',
          trailing: IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh))),
        SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
          for (var i = 0; i < tabs.length; i++) Padding(padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(label: Text(_label(tabs[i])), avatar: Icon(_icon(tabs[i]), size: 16),
              selected: i == index, onSelected: (_) {
                if (i == index) return;
                setState(() { _tabIndex = i; _formError = null; }); _load();
              })),
        ])),
        const SizedBox(height: 12),
        if (_feedback != null) _banner(_feedback!, Icons.check_circle_outline),
        if (_scanMessage != null) _banner(_scanMessage!, Icons.verified_outlined),
        if (_actionError != null) ErrorView(message: _actionError!,
          onRetry: () { final r = _failedCorrection; if (r != null) _correctRecord(r); }),
        if (_scanError != null) ErrorView(message: _scanError!, onRetry: _openScanner),
        Expanded(child: _loading && tab != 'scan' ? const LoadingView(message: 'Loading attendance…')
          : _error != null ? ErrorView(message: _error!, onRetry: _load) : _buildTab(user.role, tab)),
      ])));
  }

  Widget _banner(String text, IconData icon) {
    final c = Theme.of(context).colorScheme;
    return Padding(padding: const EdgeInsets.only(bottom: 10), child: Container(padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.primaryContainer, borderRadius: BorderRadius.circular(10)),
      child: Row(children: [Icon(icon, color: c.onPrimaryContainer), const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: c.onPrimaryContainer)))])));
  }

  Widget _buildTab(AppRole role, String tab) => switch (tab) {
    'scan' => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionHeader(title: 'Mark your attendance',
          subtitle: 'Scan the QR displayed by your faculty. Only the server confirms attendance.'),
        FilledButton.icon(onPressed: _submitting ? null : _openScanner,
          icon: const Icon(Icons.qr_code_scanner), label: const Text('Scan attendance QR')),
        const SizedBox(height: 16),
        if (_submitting) const LoadingView(message: 'Verifying QR with server…'),
        if (_scanError == null && _scanMessage == null) const EmptyView(title: 'Ready to scan',
          subtitle: 'Point your camera at the live QR code shown in class.', icon: Icons.qr_code_2_outlined)]),
    'sessions' => _sessionsView(), 'qr' => _qrView(), 'records' => _recordsView(role), 'report' => _reportView(),
    _ => const EmptyView(title: 'Unavailable', subtitle: 'Select another tab.'),
  };

  Widget _drop<T>(T? v, String label, List<DropdownMenuItem<T>> items, ValueChanged<T?> onChanged) =>
    DropdownButtonFormField<T>(value: v, items: items, onChanged: onChanged,
      decoration: InputDecoration(labelText: label, isDense: true));

  Widget _sessionsView() => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    FilledButton.icon(onPressed: _optionsLoading ? null : (_showCreate ? _load : _openCreate),
      icon: Icon(_showCreate ? Icons.close : Icons.add), label: Text(_showCreate ? 'Hide form' : 'Create session')),
    const SizedBox(height: 12),
    if (_optionsLoading) const LoadingView(message: 'Loading subjects and classes…'),
    if (_formError != null) ErrorView(message: _formError!, onRetry: _createSession),
    if (_showCreate && !_optionsLoading && _formError == null) _createForm(),
    const SizedBox(height: 12),
    Expanded(child: _sessions.isEmpty
      ? const EmptyView(title: 'No attendance sessions', subtitle: 'Create a session to generate a signed QR code.')
      : RefreshIndicator(onRefresh: _load, child: GridView.builder(padding: const EdgeInsets.only(bottom: 20),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: context.isCompact ? 1 : 2, mainAxisExtent: 128, crossAxisSpacing: 12, mainAxisSpacing: 12),
          itemCount: _sessions.length, itemBuilder: (_, i) => _sessionCard(_sessions[i])))),
  ]);

  Widget _createForm() => Card(child: Padding(padding: const EdgeInsets.all(16), child: Form(key: _formKey,
    child: Wrap(spacing: 16, runSpacing: 0, children: [
      SizedBox(width: 240, child: _drop<String>(_subjectId, 'Subject',
        _subjects.map((s) => DropdownMenuItem(value: s.id, child: Text('${s.code} — ${s.name}'))).toList(),
        (v) => setState(() => _subjectId = v))),
      SizedBox(width: 220, child: _drop<String>(_classId, 'Class',
        _classes.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
        (v) => setState(() => _classId = v))),
      SizedBox(width: 190, child: TextFormField(controller: _date,
        decoration: InputDecoration(labelText: 'Session date', isDense: true,
          suffixIcon: IconButton(tooltip: 'Pick date', icon: const Icon(Icons.calendar_today), onPressed: () async {
            final p = await showDatePicker(context: context, initialDate: DateTime.now(), firstDate: DateTime(2020), lastDate: DateTime(2100));
            if (p != null && mounted) setState(() => _date.text = p.toIso8601String().substring(0, 10));
          })), validator: (v) => InputValidators.required(v, 'Session date', min: 10, max: 10))),
      SizedBox(width: 180, child: _drop<int>(_validity, 'Validity', const [
        DropdownMenuItem(value: 30, child: Text('30 seconds')), DropdownMenuItem(value: 60, child: Text('60 seconds')),
        DropdownMenuItem(value: 120, child: Text('120 seconds'))], (v) => setState(() => _validity = v ?? 60))),
      FilledButton(onPressed: _submitting ? null : _createSession, child: Text(_submitting ? 'Creating…' : 'Create session')),
    ]))));

  Widget _sessionCard(AttendanceSessionModel s) => Card(child: Padding(padding: const EdgeInsets.all(14),
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(s.subjectName ?? s.subjectId, style: Theme.of(context).textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
      Text('${s.className ?? s.classId} · ${s.sessionDate} · ${s.status}', style: Theme.of(context).textTheme.bodySmall),
      const SizedBox(height: 8), Text('Present ${s.presentCount} / ${s.totalEligible}',
        style: Theme.of(context).textTheme.labelLarge), const Spacer(),
      FilledButton.icon(onPressed: () => _showQr(s), icon: const Icon(Icons.qr_code), label: const Text('Show QR')),
    ])));

  Widget _qrView() {
    final s = _qrSession;
    if (s == null) return Column(children: [
      const EmptyView(title: 'No session selected',
        subtitle: 'Open Sessions and tap "Show QR" on a session.', icon: Icons.qr_code_2_outlined),
      TextButton(onPressed: () => setState(() => _tabIndex = 0), child: const Text('Go to sessions'))]);
    return ListView(padding: const EdgeInsets.only(bottom: 20), children: [
      MetricCard(label: '${s.subjectName ?? s.subjectId} · ${s.className ?? s.classId}',
        value: _secondsLeft > 0 ? '${_secondsLeft}s left' : 'Expired', icon: Icons.timer_outlined,
        caption: 'Present ${s.presentCount} / ${s.totalEligible} · Valid ${s.validitySeconds}s'),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(20), child: Column(children: [
        if (_qrToken != null && _qrToken!.isNotEmpty)
          QrImageView(data: _qrToken!, version: QrVersions.auto, size: 220, backgroundColor: Colors.white)
        else const EmptyView(title: 'No QR token', subtitle: 'Refresh to generate a new code.'),
        const SizedBox(height: 14),
        FilledButton.icon(onPressed: _submitting ? null : () => _refreshQr(s),
          icon: const Icon(Icons.refresh), label: const Text('Refresh QR')),
        if (_formError != null) ...[const SizedBox(height: 12), ErrorView(message: _formError!, onRetry: () => _refreshQr(s))],
      ]))),
    ]);
  }

  Widget _recordsView(AppRole role) => _records.isEmpty
    ? const EmptyView(title: 'No attendance records', subtitle: 'Records will appear once sessions are marked.')
    : RefreshIndicator(onRefresh: _load, child: ListView.separated(padding: const EdgeInsets.only(bottom: 20),
        itemCount: _records.length, separatorBuilder: (_, __) => const SizedBox(height: 10), itemBuilder: (_, i) {
          final r = _records[i];
          return Card(child: ListTile(leading: const Icon(Icons.fact_check_outlined),
            title: Text(role == AppRole.admin
              ? '${r.studentName ?? r.studentUserId} · ${r.subjectName ?? r.sessionId}' : '${r.subjectName ?? r.sessionId}'),
            subtitle: Text('${r.status.toUpperCase()} · ${r.date ?? r.markedAt}'),
            trailing: role == AppRole.admin ? FilledButton.tonal(
              onPressed: () => _correctRecord(r), child: const Text('Correct')) : null));
        }));

  Widget _reportView() => Column(children: [
    MetricCard(label: 'Report entries', value: _loading ? '—' : '${_report.length}',
      icon: Icons.bar_chart_outlined, caption: 'Subject-wise attendance from the server'),
    const SizedBox(height: 12),
    Expanded(child: _report.isEmpty
      ? const EmptyView(title: 'No report available', subtitle: 'Subject-wise percentages appear once attendance is recorded.')
      : ListView.separated(padding: const EdgeInsets.only(bottom: 20), itemCount: _report.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10), itemBuilder: (_, i) {
            final r = _report[i], pct = _d(r['percentage']) ?? 0;
            return Card(child: ListTile(title: Text(_s(r['subjectName'] ?? r['subject'] ?? r['name'])),
              subtitle: Text('${_i(r['presentCount'] ?? r['present'])} / ${_i(r['totalEligible'] ?? r['total'])} · ${pct.toStringAsFixed(1)}%'),
              trailing: SizedBox(width: 96, child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0)))));
          })),
  ]);
}
