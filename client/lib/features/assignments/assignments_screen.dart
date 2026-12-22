import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../core/responsive/breakpoints.dart';
import '../../core/validation/input_validators.dart';
import '../../data/models/campus_models.dart';
import '../../domain/entities/role.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';
import '../common/ui_states.dart';

const _statuses = <String>['pending', 'submitted', 'late', 'reviewed', 'returned'];

List<Map<String, dynamic>> _extractList(Map<String, dynamic> res, List<String> keys) {
  for (final key in [...keys, 'items', 'value', 'data']) {
    final raw = res[key];
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
  }
  return const <Map<String, dynamic>>[];
}

String _countdown(String dueAt) {
  final due = DateTime.tryParse(dueAt)?.toLocal();
  if (due == null) return 'Due date unavailable';
  final diff = due.difference(DateTime.now());
  final a = diff.abs();
  final label = '${a.inDays}d ${a.inHours % 24}h ${a.inMinutes % 60}m';
  return diff.isNegative ? 'Overdue by $label' : 'Due in $label';
}

Widget _field(TextEditingController c, String label, {int maxLines = 1, String? hint,
    TextInputType? keyboard, String? Function(String?)? validator}) => TextFormField(
  controller: c, maxLines: maxLines, keyboardType: keyboard,
  decoration: InputDecoration(labelText: label, hintText: hint), validator: validator);

Map<String, dynamic> _submissionBody(Map<String, dynamic> b) {
  final note = (b['note'] ?? '').toString();
  final name = (b['fileName'] ?? '').toString();
  return {'note': note, 'attachmentFileName': name.isEmpty ? 'submission-note.txt' : name,
    'attachmentBase64': base64Encode(utf8.encode(note)), 'attachmentMimeType': 'text/plain'};
}

Widget _statusChip(String status, ColorScheme scheme) {
  final color = switch (status) {
    'submitted' || 'reviewed' => scheme.primary,
    'late' || 'returned' => scheme.tertiary,
    'pending' => scheme.outline,
    _ => scheme.error,
  };
  return Chip(label: Text(status.toUpperCase()), visualDensity: VisualDensity.compact,
      avatar: Icon(Icons.circle, size: 8, color: color));
}

class AssignmentsScreen extends ConsumerStatefulWidget {
  const AssignmentsScreen({super.key});
  @override
  ConsumerState<AssignmentsScreen> createState() => _AssignmentsScreenState();
}

class _AssignmentsScreenState extends ConsumerState<AssignmentsScreen> {
  final _search = TextEditingController();
  List<AssignmentModel> _items = [];
  String _statusFilter = 'all';
  bool _loading = true, _acting = false;
  String? _error;

  @override
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _search.dispose(); super.dispose(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final res = await ref.read(apiClientProvider).get('/api/v1/assignments');
      if (!mounted) return;
      setState(() {
        _items = _extractList(res, const ['assignments', 'results'])
            .map(AssignmentModel.fromJson).toList();
        _loading = false;
      });
    } on Failure catch (e) {
      if (!mounted) return;
      setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = 'Could not load assignments: $e'; _loading = false; });
    }
  }

  Future<void> _notify(String message) async {
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _post(String path, Map<String, dynamic> body, String success) async {
    setState(() => _acting = true);
    try {
      await ref.read(apiClientProvider).post(path, body);
      await _notify(success);
      await _load();
      return true;
    } on Failure catch (e) {
      await _notify(e.message);
      return false;
    } catch (e) {
      await _notify('Request failed: $e');
      return false;
    } finally { if (mounted) setState(() => _acting = false); }
  }

  Future<void> _openSubmissions(AssignmentModel a) async {
    await showModalBottomSheet<void>(context: context, isScrollControlled: true,
      builder: (_) => _SubmissionsSheet(assignment: a, acting: _acting,
        onGrade: (id, body) => _post('/api/v1/submissions/$id/grade', body, 'Submission graded')));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).user?.role;
    final isStudent = role == AppRole.student;
    final q = _search.text.trim().toLowerCase();
    final visible = _items.where((a) {
      final matchesStatus = _statusFilter == 'all' || a.status == _statusFilter;
      final matchesQuery = q.isEmpty || a.title.toLowerCase().contains(q) ||
          a.description.toLowerCase().contains(q) || a.subjectId.toLowerCase().contains(q);
      return matchesStatus && matchesQuery;
    }).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionHeader(title: 'Assignments',
        subtitle: isStudent ? 'Track deadlines, submit work and view released marks'
            : 'Create assignments, review submissions and release grades',
        trailing: !isStudent ? FilledButton.icon(
          onPressed: _acting ? null : () => showModalBottomSheet<bool>(
            context: context, isScrollControlled: true,
            builder: (_) => _FormSheet(title: 'Create assignment',
              submitLabel: 'Create assignment', acting: _acting,
              withDue: true, withEnabled: true,
              fields: [
                _FieldDef('title', 'Title', validator: (v) =>
                    InputValidators.required(v, 'Title', min: 3)),
                _FieldDef('description', 'Description', maxLines: 4, validator: (v) =>
                    InputValidators.required(v, 'Description', min: 5, max: 5000)),
                _FieldDef('subjectId', 'Subject ID', validator: (v) =>
                    InputValidators.required(v, 'Subject ID', min: 1, max: 120)),
                _FieldDef('classId', 'Class ID', validator: (v) =>
                    InputValidators.required(v, 'Class ID', min: 1, max: 120)),
              ],
              onSubmit: (b) => _post('/api/v1/assignments', b, 'Assignment created'))),
          icon: const Icon(Icons.add), label: const Text('New assignment')) : null),
      if (_loading) const Expanded(child: LoadingView(message: 'Loading assignments…'))
      else if (_error != null) Expanded(child: ErrorView(message: _error!, onRetry: _load))
      else ...[
        const SizedBox(height: 4),
        TextField(controller: _search, onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Search by title, description or subject',
              prefixIcon: Icon(Icons.search), isDense: true)),
        const SizedBox(height: 10),
        SizedBox(height: 36, child: ListView.separated(scrollDirection: Axis.horizontal,
          itemCount: _statuses.length + 1,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (_, i) {
            final s = i == 0 ? 'all' : _statuses[i - 1];
            return ChoiceChip(label: Text(s == 'all' ? 'All' : s),
              selected: _statusFilter == s,
              onSelected: (v) { if (v) setState(() => _statusFilter = s); });
          })),
        const SizedBox(height: 12),
        Expanded(child: visible.isEmpty
            ? const EmptyView(title: 'No assignments',
                subtitle: 'Adjust your search or status filter.', icon: Icons.assignment_outlined)
            : RefreshIndicator(onRefresh: _load,
                child: ListView.separated(padding: const EdgeInsets.only(bottom: 24),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _AssignmentCard(
                    assignment: visible[i], isStudent: isStudent, acting: _acting,
                    onSubmit: (b) => _post('/api/v1/assignments/${visible[i].id}/submit',
                        b, 'Work submitted'),
                    onSubmissions: () => _openSubmissions(visible[i]))))),
      ],
    ]);
  }

}

class _AssignmentCard extends StatelessWidget {
  const _AssignmentCard({required this.assignment, required this.isStudent,
      required this.acting, required this.onSubmit, required this.onSubmissions});
  final AssignmentModel assignment;
  final bool isStudent;
  final bool acting;
  final Future<bool> Function(Map<String, dynamic>) onSubmit;
  final VoidCallback onSubmissions;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, children: [
          _statusChip(assignment.status ?? 'pending', scheme),
          if (!assignment.submissionEnabled) Chip(
            label: const Text('SUBMISSIONS CLOSED'), visualDensity: VisualDensity.compact,
            backgroundColor: scheme.errorContainer),
        ]),
        const SizedBox(height: 8), Text(assignment.title, style: text.titleMedium),
        const SizedBox(height: 6), Text(assignment.description, style: text.bodyMedium),
        const SizedBox(height: 10),
        Wrap(spacing: 14, runSpacing: 6, children: [
          Text('Subject: ${assignment.subjectId}', style: text.bodySmall),
          Text('Class: ${assignment.classId}', style: text.bodySmall),
          Text(_countdown(assignment.dueAt),
              style: text.bodySmall?.copyWith(color: scheme.secondary)),
        ]),
        if (assignment.marks != null || assignment.feedback != null) ...[
          const SizedBox(height: 10),
          Container(width: double.infinity, padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: scheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(10)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (assignment.marks != null)
                Text('Marks: ${assignment.marks}', style: text.titleSmall),
              if (assignment.feedback != null)
                Text('Feedback: ${assignment.feedback}', style: text.bodySmall),
            ])),
        ],
        const SizedBox(height: 10),
        Align(alignment: Alignment.centerRight, child: isStudent
          ? FilledButton.tonalIcon(
              onPressed: acting || !assignment.submissionEnabled ? null
                  : () => showModalBottomSheet<bool>(context: context, isScrollControlled: true,
                      builder: (_) => _FormSheet(
                        title: 'Submit: ${assignment.title}',
                        subtitle: _countdown(assignment.dueAt),
                        submitLabel: 'Submit work', acting: acting,
                        fields: [
                          _FieldDef('note', 'Submission note', maxLines: 5,
                              hint: 'Paste your answer or notes', validator: (v) =>
                                  InputValidators.required(v, 'Submission note', min: 2, max: 10000)),
                          _FieldDef('fileName', 'File name (optional)',
                              hint: 'submission-note.txt'),
                        ],
                        onSubmit: (b) => onSubmit(_submissionBody(b)))),
              icon: const Icon(Icons.upload_file), label: const Text('Submit work'))
          : OutlinedButton.icon(onPressed: acting ? null : onSubmissions,
              icon: const Icon(Icons.grading),
              label: const Text('Submissions & grading'))),
      ])));
  }
}

class _FieldDef {
  const _FieldDef(this.key, this.label, {this.maxLines = 1, this.hint, this.keyboard,
      this.validator, this.dropdown});
  final String key, label;
  final int maxLines;
  final String? hint;
  final TextInputType? keyboard;
  final String? Function(String?)? validator;
  final Map<String, String>? dropdown;
}

class _FormSheet extends StatefulWidget {
  const _FormSheet({required this.title, this.subtitle, required this.fields,
      this.withDue = false, this.withEnabled = false, required this.submitLabel,
      required this.acting, required this.onSubmit});
  final String title;
  final String? subtitle;
  final List<_FieldDef> fields;
  final bool withDue, withEnabled, acting;
  final String submitLabel;
  final Future<bool> Function(Map<String, dynamic>) onSubmit;
  @override State<_FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<_FormSheet> {
  final _form = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  final _choices = <String, String>{};
  bool _enabled = true;
  DateTime? _dueAt;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      _controllers[f.key] = TextEditingController();
      if (f.dropdown != null) _choices[f.key] = f.dropdown!.keys.first;
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) { c.dispose(); }
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final date = await showDatePicker(context: context,
      initialDate: _dueAt ?? now.add(const Duration(days: 7)),
      firstDate: now, lastDate: now.add(const Duration(days: 365)));
    if (date == null || !mounted) return;
    final time = await showTimePicker(context: context,
      initialTime: TimeOfDay.fromDateTime(_dueAt ?? now.add(const Duration(hours: 1))));
    if (time != null && mounted) setState(() => _dueAt =
        DateTime(date.year, date.month, date.day, time.hour, time.minute));
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (widget.withDue && _dueAt == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Select a due date and time')));
      return;
    }
    final payload = <String, dynamic>{
      for (final f in widget.fields)
        f.key: f.dropdown != null ? _choices[f.key] : _controllers[f.key]!.text.trim(),
      if (widget.withDue) 'dueAt': _dueAt!.toIso8601String(),
      if (widget.withEnabled) 'submissionEnabled': _enabled,
    };
    if (await widget.onSubmit(payload) && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.pagePadding, 20, context.pagePadding,
        20 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(child: Form(key: _form,
      child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.title, style: Theme.of(context).textTheme.titleLarge),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 6),
          Text(widget.subtitle!, style: Theme.of(context).textTheme.bodySmall)],
        const SizedBox(height: 12),
        for (final f in widget.fields) ...[
          if (f.dropdown != null)
            DropdownButtonFormField<String>(value: _choices[f.key],
              decoration: InputDecoration(labelText: f.label),
              items: f.dropdown!.entries.map((e) => DropdownMenuItem(
                  value: e.key, child: Text(e.value))).toList(),
              onChanged: (v) => setState(() =>
                  _choices[f.key] = v ?? f.dropdown!.keys.first))
          else _field(_controllers[f.key]!, f.label, maxLines: f.maxLines,
              hint: f.hint, keyboard: f.keyboard, validator: f.validator),
          const SizedBox(height: 10),
        ],
        if (widget.withDue) Row(children: [
          Expanded(child: Text(_dueAt == null ? 'No due date' : 'Due ${_dueAt!.toLocal()}')),
          TextButton.icon(onPressed: _pickDue, icon: const Icon(Icons.schedule),
              label: const Text('Pick due')),
        ]),
        if (widget.withEnabled) SwitchListTile(value: _enabled,
            title: const Text('Allow submissions'),
            onChanged: (v) => setState(() => _enabled = v)),
        FilledButton(onPressed: widget.acting ? null : _submit,
            child: Text(widget.acting ? 'Saving…' : widget.submitLabel)),
      ]))),
  );
}

class _SubmissionsSheet extends StatefulWidget {
  const _SubmissionsSheet({required this.assignment, required this.acting, required this.onGrade});
  final AssignmentModel assignment;
  final bool acting;
  final Future<bool> Function(String, Map<String, dynamic>) onGrade;
  @override State<_SubmissionsSheet> createState() => _SubmissionsSheetState();
}

class _SubmissionsSheetState extends State<_SubmissionsSheet> {
  List<Map<String, dynamic>> _rows = [];
  bool _loading = true;
  String? _error;
  @override void initState() { super.initState(); _load(); }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final res = await ref.read(apiClientProvider).get(
        '/api/v1/assignments/${widget.assignment.id}/submissions',
        {'assignmentId': widget.assignment.id});
      if (!mounted) return;
      setState(() {
        _rows = _extractList(res, const ['submissions', 'results']);
        _loading = false;
      });
    } on Failure catch (e) {
      if (!mounted) return;
      setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = 'Could not load submissions: $e'; _loading = false; });
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.pagePadding, 20, context.pagePadding, 24),
    child: Column(mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('Submissions: ${widget.assignment.title}',
          style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      if (_loading) const Padding(padding: EdgeInsets.all(20), child: LinearProgressIndicator())
      else if (_error != null) ErrorView(message: _error!, onRetry: _load)
      else if (_rows.isEmpty) const EmptyView(title: 'No submissions yet',
          subtitle: 'Student submissions will appear here.')
      else ConstrainedBox(constraints: const BoxConstraints(maxHeight: 460),
          child: ListView.separated(shrinkWrap: true, itemCount: _rows.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final row = _rows[i], id = (row['id'] ?? '').toString();
              return Card(child: Padding(padding: const EdgeInsets.all(12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text((row['studentName'] ?? row['studentUserId'] ?? 'Student').toString(),
                      style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, children: [
                    _statusChip((row['status'] ?? 'pending').toString(),
                        Theme.of(context).colorScheme),
                    if (row['submittedAt'] != null) Text('Submitted ${row['submittedAt']}',
                        style: Theme.of(context).textTheme.bodySmall),
                    if (row['marks'] != null) Text('Marks: ${row['marks']}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ]),
                  if (row['feedback'] != null) Text('Feedback: ${row['feedback']}',
                      style: Theme.of(context).textTheme.bodySmall),
                  Align(alignment: Alignment.centerRight, child: TextButton.icon(
                    onPressed: widget.acting || id.isEmpty ? null : () async {
                      final ok = await showModalBottomSheet<bool>(context: context,
                        isScrollControlled: true,
                        builder: (_) => _GradeSheet(acting: widget.acting,
                          onSubmit: (b) => widget.onGrade(id, b)));
                      if (ok == true) await _load();
                    }, icon: const Icon(Icons.grading), label: const Text('Grade'))),
                ])));
            })),
    ));
}

class _GradeSheet extends StatefulWidget {
  const _GradeSheet({required this.acting, required this.onSubmit});
  final bool acting;
  final Future<bool> Function(Map<String, dynamic>) onSubmit;
  @override State<_GradeSheet> createState() => _GradeSheetState();
}

class _GradeSheetState extends State<_GradeSheet> {
  final _form = GlobalKey<FormState>();
  final _marks = TextEditingController(), _feedback = TextEditingController();
  String _status = 'reviewed';
  @override void dispose() { _marks.dispose(); _feedback.dispose(); super.dispose(); }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final ok = await widget.onSubmit({'marks': double.parse(_marks.text.trim()),
      'feedback': _feedback.text.trim(), 'status': _status});
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(context.pagePadding, 20, context.pagePadding,
        20 + MediaQuery.viewInsetsOf(context).bottom),
    child: SingleChildScrollView(child: Form(key: _form,
      child: Column(mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Grade submission', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 12),
        _field(_marks, 'Marks', keyboard: const TextInputType.numberWithOptions(decimal: true),
          validator: (v) {
            final value = double.tryParse((v ?? '').trim());
            return (value == null || value < 0) ? 'Enter a non-negative mark' : null;
          }),
        const SizedBox(height: 10), DropdownButtonFormField<String>(value: _status,
          decoration: const InputDecoration(labelText: 'Outcome'),
          items: const [DropdownMenuItem(value: 'reviewed', child: Text('Reviewed')),
              DropdownMenuItem(value: 'returned', child: Text('Returned for revision'))],
          onChanged: (v) => setState(() => _status = v ?? 'reviewed')),
        const SizedBox(height: 10), _field(_feedback, 'Feedback', maxLines: 4,
            validator: (v) => InputValidators.required(v, 'Feedback', min: 2, max: 5000)),
        const SizedBox(height: 14),
        FilledButton(onPressed: widget.acting ? null : _submit,
            child: Text(widget.acting ? 'Saving…' : 'Save grade')),
      ]))),
  );
}
