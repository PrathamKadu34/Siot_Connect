import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/breakpoints.dart';
import '../../core/validation/input_validators.dart';
import '../../data/models/academic_models.dart';
import '../../data/models/campus_models.dart';
import '../../domain/entities/department.dart';
import '../../domain/entities/role.dart';
import '../../domain/permissions/permission_matrix.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';
import '../common/ui_states.dart';

String _s(Object? v) => v?.toString() ?? '';
int _i(Object? v) => v is num ? v.toInt() : int.tryParse(_s(v)) ?? 0;

/// Normalizes camelCase / snake_case keys so typed model factories do not throw.
Map<String, dynamic> _norm(Map<String, dynamic> j) => <String, dynamic>{
  'id': _s(j['id']), 'label': _s(j['label']), 'number': _i(j['number']),
  'departmentId': _s(j['departmentId'] ?? j['department_id']),
  'semesterId': _s(j['semesterId'] ?? j['semester_id']),
  'academicYearId': _s(j['academicYearId'] ?? j['academic_year_id']),
  'code': _s(j['code']), 'name': _s(j['name']),
  'isActive': j['isActive'] ?? j['is_active'] ?? false,
};

List<Map<String, dynamic>> _itemsOf(Map<String, dynamic> data, String group) {
  const keys = <String, List<String>>{
    'subjects': ['subjects', 'items', 'value'],
    'classes': ['classes', 'items', 'value'],
    'timetables': ['timetables', 'entries', 'items', 'value'],
    'assignments': ['assignments', 'items', 'value'],
    'performance': ['performance', 'records', 'items', 'value'],
    'years': ['academicYears', 'years', 'items', 'value'],
    'semesters': ['semesters', 'items', 'value'],
  };
  for (final key in keys[group] ?? const ['items', 'value']) {
    final v = data[key];
    if (v is List<dynamic>) return v.whereType<Map<String, dynamic>>().toList();
  }
  return <Map<String, dynamic>>[];
}

String _deptLabel(String code) {
  for (final d in Department.all) { if (d.code == code) return d.name; }
  return code;
}

class _TabDef {
  const _TabDef(this.key, this.label, this.icon, this.viewPerm, this.managePerm);
  final String key, label, viewPerm, managePerm;
  final IconData icon;
}

const List<_TabDef> _tabs = <_TabDef>[
  _TabDef('subjects', 'Subjects', Icons.book_outlined, 'academic.subjects.view', 'academic.subjects.manage'),
  _TabDef('classes', 'Classes', Icons.class_outlined, 'academic.classes.view', 'academic.classes.manage'),
  _TabDef('timetables', 'Timetable', Icons.schedule, 'academic.timetable.view', 'academic.timetable.manage'),
  _TabDef('assignments', 'Faculty assignments', Icons.assignment_ind_outlined, 'academic.subjects.manage', 'academic.subjects.manage'),
  _TabDef('performance', 'Performance', Icons.bar_chart_outlined, 'academic.performance.view', 'academic.performance.manage'),
];

/// Role-scoped academic structure, timetable, faculty assignments and performance.
class AcademicScreen extends ConsumerStatefulWidget {
  const AcademicScreen({super.key});
  @override
  ConsumerState<AcademicScreen> createState() => _AcademicScreenState();
}

class _AcademicScreenState extends ConsumerState<AcademicScreen> {
  final _formKey = GlobalKey<FormState>();
  final _fields = <String, TextEditingController>{
    for (final k in const ['code', 'name', 'startTime', 'endTime', 'room', 'staffUserId', 'studentUserId', 'marks'])
      k: TextEditingController(),
  };
  int _tabIndex = 0;
  List<Map<String, dynamic>> _items = <Map<String, dynamic>>[];
  List<AcademicYearModel> _years = <AcademicYearModel>[];
  List<SemesterModel> _semesters = <SemesterModel>[];
  List<ClassModel> _classes = <ClassModel>[];
  List<SubjectModel> _subjects = <SubjectModel>[];
  String _departmentId = Department.all.first.code;
  String? _yearId, _semesterId, _classId, _subjectId;
  int _dayOfWeek = 1;
  bool _loading = false, _creating = false, _submitting = false, _optionsLoading = false;
  String? _error, _formError;

  @override
  void dispose() { for (final c in _fields.values) { c.dispose(); } super.dispose(); }

  String _text(String key) => (_fields[key]?.text ?? '').trim();

  List<_TabDef> _visibleTabs(AppRole role) => _tabs.where((t) =>
      PermissionMatrix.can(role, t.viewPerm) ||
      (t.key == 'assignments' && PermissionMatrix.can(role, 'academic.assigned_info.edit'))).toList();

  Future<void> _load() async {
    final user = ref.read(authControllerProvider).user;
    if (user == null) return;
    final tabs = _visibleTabs(user.role);
    final tab = tabs[_tabIndex.clamp(0, tabs.length - 1)].key;
    setState(() { _loading = true; _error = null; });
    try {
      final ApiClient api = ref.read(apiClientProvider);
      final query = user.role == AppRole.staff ? <String, String>{'scope': 'assigned'} : null;
      final data = await api.get('/api/v1/academic/$tab', query);
      if (mounted) setState(() => _items = _itemsOf(data, tab));
    } on Failure catch (e) { if (mounted) setState(() => _error = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _error = 'Could not load $tab: $e'); }
    finally { if (mounted) setState(() => _loading = false); }
  }

  Future<void> _openCreate() async {
    setState(() { _optionsLoading = true; _formError = null; });
    try {
      final ApiClient api = ref.read(apiClientProvider);
      final r = await Future.wait(<Future<Map<String, dynamic>>>[
        api.get('/api/v1/academic/years'), api.get('/api/v1/academic/semesters'),
        api.get('/api/v1/academic/classes'), api.get('/api/v1/academic/subjects'),
      ]);
      if (!mounted) return;
      setState(() {
        _years = _itemsOf(r[0], 'years').map((j) => AcademicYearModel.fromJson(_norm(j))).toList();
        _semesters = _itemsOf(r[1], 'semesters').map((j) => SemesterModel.fromJson(_norm(j))).toList();
        _classes = _itemsOf(r[2], 'classes').map((j) => ClassModel.fromJson(_norm(j))).toList();
        _subjects = _itemsOf(r[3], 'subjects').map((j) => SubjectModel.fromJson(_norm(j))).toList();
        _yearId ??= _years.isEmpty ? null : _years.first.id;
        _semesterId ??= _semesters.isEmpty ? null : _semesters.first.id;
        _classId ??= _classes.isEmpty ? null : _classes.first.id;
        _subjectId ??= _subjects.isEmpty ? null : _subjects.first.id;
        _creating = true;
      });
    } on Failure catch (e) { if (mounted) setState(() => _formError = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _formError = 'Could not load form options: $e'); }
    finally { if (mounted) setState(() => _optionsLoading = false); }
  }

  Map<String, dynamic> _bodyFor(String tab) {
    final body = <String, dynamic>{
      'departmentId': _departmentId,
      if (_yearId != null) 'academicYearId': _yearId,
      if (_semesterId != null) 'semesterId': _semesterId,
      if (_classId != null) 'classId': _classId,
      if (_subjectId != null) 'subjectId': _subjectId,
    };
    if (tab == 'subjects' || tab == 'classes') {
      body['name'] = _text('name');
      if (tab == 'subjects') body['code'] = _text('code');
    } else if (tab == 'timetables') {
      body.addAll(<String, dynamic>{'dayOfWeek': _dayOfWeek, 'startTime': _text('startTime'),
        'endTime': _text('endTime'), 'room': _text('room')});
    } else if (tab == 'assignments') {
      body['staffUserId'] = _text('staffUserId');
    } else if (tab == 'performance') {
      body['studentUserId'] = _text('studentUserId');
      body['marks'] = num.tryParse(_text('marks')) ?? 0;
    }
    return body;
  }

  Future<void> _submitCreate(String tab) async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    final missing = tab == 'subjects' || tab == 'classes'
        ? _semesterId == null : _classId == null || _subjectId == null;
    if (missing) {
      setState(() => _formError = 'Required reference data is unavailable. Retry loading options.');
      return;
    }
    setState(() { _submitting = true; _formError = null; });
    try {
      final ApiClient api = ref.read(apiClientProvider);
      final data = await api.post('/api/v1/academic/$tab', _bodyFor(tab));
      if (!mounted) return;
      for (final c in _fields.values) { c.clear(); }
      setState(() => _creating = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text((data['message'] as String?) ?? 'Saved successfully.')));
      await _load();
    } on Failure catch (e) { if (mounted) setState(() => _formError = e.message); }
    on Exception catch (e) { if (mounted) setState(() => _formError = 'Could not save: $e'); }
    finally { if (mounted) setState(() => _submitting = false); }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authControllerProvider).user;
    if (user == null) return const LoadingView(message: 'Restoring session…');
    final tabs = _visibleTabs(user.role);
    if (tabs.isEmpty) {
      return const EmptyView(title: 'No academic access',
          subtitle: 'Your role does not grant access to academic screens.');
    }
    final index = _tabIndex.clamp(0, tabs.length - 1);
    final tab = tabs[index];
    final canManage = PermissionMatrix.can(user.role, tab.managePerm);
    return Padding(
      padding: EdgeInsets.all(context.pagePadding),
      child: context.constrainedContent(Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(title: 'Academic management',
            subtitle: '${tab.label} · ${PermissionMatrix.scopeOf(user.role)} scope',
            trailing: IconButton(tooltip: 'Refresh', onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh))),
          SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
            for (var i = 0; i < tabs.length; i++)
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(
                label: Text(tabs[i].label), avatar: Icon(tabs[i].icon, size: 16),
                selected: i == index,
                onSelected: (_) {
                  if (i == index) return;
                  setState(() { _tabIndex = i; _creating = false; _formError = null; });
                  _load();
                },
              )),
          ])),
          const SizedBox(height: 16),
          MetricCard(label: '${tab.label} records',
            value: _loading ? '—' : '${_items.length}', icon: tab.icon,
            caption: user.role == AppRole.student ? 'Read-only view of your academic data'
                : user.role == AppRole.staff ? 'Scoped to your assigned data by the server'
                : 'Server-scoped institutional records'),
          const SizedBox(height: 12),
          if (canManage) _buildCreatePanel(tab),
          Expanded(child: _loading
            ? const LoadingView(message: 'Loading academic records…')
            : _error != null ? ErrorView(message: _error!, onRetry: _load)
            : _items.isEmpty ? EmptyView(title: 'No ${tab.label.toLowerCase()} yet',
                subtitle: canManage ? 'Create the first record using the form above.'
                    : 'No records have been published for your scope.')
            : RefreshIndicator(onRefresh: _load, child: GridView.builder(
                padding: const EdgeInsets.only(bottom: 20),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: context.isCompact ? 1 : 2, mainAxisExtent: 96,
                  crossAxisSpacing: 12, mainAxisSpacing: 12),
                itemCount: _items.length,
                itemBuilder: (_, i) => _AcademicTile(tab: tab.key, data: _items[i]),
              ))),
        ],
      )),
    );
  }

  Widget _buildCreatePanel(_TabDef tab) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    FilledButton.icon(
      onPressed: _optionsLoading ? null : (_creating ? _load : _openCreate),
      icon: Icon(_creating ? Icons.close : Icons.add),
      label: Text(_creating ? 'Hide creation form' : 'Create ${tab.label}')),
    const SizedBox(height: 10),
    if (_optionsLoading) const LoadingView(message: 'Loading form options…'),
    if (_formError != null) ErrorView(message: _formError!, onRetry: () => _submitCreate(tab.key)),
    if (_creating && !_optionsLoading && _formError == null)
      _CreateForm(formKey: _formKey, fields: _fields, tab: tab.key,
        departmentId: _departmentId, yearId: _yearId, semesterId: _semesterId,
        classId: _classId, subjectId: _subjectId, dayOfWeek: _dayOfWeek,
        years: _years, semesters: _semesters, classes: _classes, subjects: _subjects,
        submitting: _submitting,
        onDepartment: (v) => setState(() => _departmentId = v ?? _departmentId),
        onYear: (v) => setState(() => _yearId = v),
        onSemester: (v) => setState(() => _semesterId = v),
        onClass: (v) => setState(() => _classId = v),
        onSubject: (v) => setState(() => _subjectId = v),
        onDay: (v) => setState(() => _dayOfWeek = v ?? 1),
        onSubmit: () => _submitCreate(tab.key)),
    const SizedBox(height: 12),
  ]);
}

class _CreateForm extends StatelessWidget {
  const _CreateForm({
    required this.formKey, required this.fields, required this.tab,
    required this.departmentId, required this.yearId, required this.semesterId,
    required this.classId, required this.subjectId, required this.dayOfWeek,
    required this.years, required this.semesters, required this.classes,
    required this.subjects, required this.submitting,
    required this.onDepartment, required this.onYear, required this.onSemester,
    required this.onClass, required this.onSubject, required this.onDay,
    required this.onSubmit,
  });
  final GlobalKey<FormState> formKey;
  final Map<String, TextEditingController> fields;
  final String tab, departmentId;
  final String? yearId, semesterId, classId, subjectId;
  final int dayOfWeek;
  final List<AcademicYearModel> years;
  final List<SemesterModel> semesters;
  final List<ClassModel> classes;
  final List<SubjectModel> subjects;
  final bool submitting;
  final ValueChanged<String?> onDepartment, onYear, onSemester, onClass, onSubject;
  final ValueChanged<int?> onDay;
  final VoidCallback onSubmit;

  Widget _box(double width, Widget child) => SizedBox(width: width, child: child);
  Widget _field(String key, String label, {TextInputType? type}) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextFormField(controller: fields[key], keyboardType: type,
      decoration: InputDecoration(labelText: label, isDense: true),
      validator: (v) => InputValidators.required(v, label, min: 2, max: 120)));
  Widget _drop<T>(T? value, String label, List<DropdownMenuItem<T>> items,
      ValueChanged<T?> onChanged) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: DropdownButtonFormField<T>(value: value, items: items, onChanged: onChanged,
      decoration: InputDecoration(labelText: label, isDense: true)));

  @override
  Widget build(BuildContext context) => Card(child: Padding(
    padding: const EdgeInsets.all(16),
    child: Form(key: formKey, child: Wrap(spacing: 16, runSpacing: 0, children: [
      _box(280, _drop<String>(departmentId, 'Department',
        Department.all.map((d) => DropdownMenuItem(value: d.code, child: Text('${d.code} — ${d.name}'))).toList(),
        onDepartment)),
      if (years.isNotEmpty) _box(220, _drop<String>(yearId, 'Academic year',
        years.map((y) => DropdownMenuItem(value: y.id, child: Text(y.label))).toList(), onYear)),
      if (semesters.isNotEmpty && tab != 'assignments') _box(200, _drop<String>(semesterId, 'Semester',
        semesters.map((s) => DropdownMenuItem(value: s.id, child: Text('Semester ${s.number}'))).toList(), onSemester)),
      if (classes.isNotEmpty && tab != 'subjects' && tab != 'classes') _box(220, _drop<String>(classId, 'Class',
        classes.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(), onClass)),
      if (subjects.isNotEmpty && tab != 'subjects' && tab != 'classes') _box(220, _drop<String>(subjectId, 'Subject',
        subjects.map((s) => DropdownMenuItem(value: s.id, child: Text('${s.code} — ${s.name}'))).toList(), onSubject)),
      if (tab == 'subjects') ...[
        _box(220, _field('code', 'Subject code')), _box(260, _field('name', 'Subject name')),
      ],
      if (tab == 'classes') _box(260, _field('name', 'Class name')),
      if (tab == 'timetables') ...[
        _box(180, _drop<int>(dayOfWeek, 'Day of week',
          [for (var d = 1; d <= 7; d++) DropdownMenuItem<int>(value: d, child: Text('Day $d'))], onDay)),
        _box(150, _field('startTime', 'Start (HH:MM)')),
        _box(150, _field('endTime', 'End (HH:MM)')),
        _box(180, _field('room', 'Room')),
      ],
      if (tab == 'assignments') _box(260, _field('staffUserId', 'Staff user ID')),
      if (tab == 'performance') ...[
        _box(260, _field('studentUserId', 'Student user ID')),
        _box(160, _field('marks', 'Marks', type: TextInputType.number)),
      ],
      FilledButton(onPressed: submitting ? null : onSubmit,
        child: Text(submitting ? 'Saving…' : 'Save ${tab}')),
    ]))));
}

class _AcademicTile extends StatelessWidget {
  const _AcademicTile({required this.tab, required this.data});
  final String tab;
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final j = _norm(data);
    final title = switch (tab) {
      'subjects' => (() { final s = SubjectModel.fromJson(j); return '${s.code} — ${s.name}'; })(),
      'classes' => ClassModel.fromJson(j).name,
      'timetables' => (() { final t = TimetableEntryModel.fromJson(j..putIfAbsent('subjectName', () => 'Subject'));
          return 'Day ${t.dayOfWeek} · ${t.startTime}–${t.endTime} · ${t.subjectName}'; })(),
      'assignments' => '${j['staffName'] ?? j['staffUserId']} → ${j['subjectName'] ?? j['subjectId']}',
      'performance' => '${j['studentName'] ?? j['studentUserId']} · ${j['subjectName'] ?? j['subjectId']}',
      _ => _s(data['name'] ?? data['id']),
    };
    final subtitle = switch (tab) {
      'subjects' || 'classes' => '${_deptLabel(j['departmentId'] as String)} · Semester ${j['semesterId']}',
      'timetables' => '${j['staffName'] ?? 'Faculty not assigned'} · Room ${j['room'] ?? '—'}',
      'assignments' => 'Class ${j['className'] ?? j['classId']} · ${_deptLabel(j['departmentId'] as String)}',
      'performance' => 'Marks: ${j['marks'] ?? '—'} · Percentage: ${j['percentage'] ?? '—'}',
      _ => '',
    };
    return Card(child: ListTile(
      leading: Icon(Icons.article_outlined, color: Theme.of(context).colorScheme.secondary),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis)));
  }
}
