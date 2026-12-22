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

const _categories = <String>[
  'all', 'general', 'academic', 'examination', 'events',
  'holidays', 'department_specific', 'emergency',
];
const _departments = <String>['IT', 'CS', 'CE', 'ME', 'AE'];

List<Map<String, dynamic>> _extractList(Map<String, dynamic> res, List<String> keys) {
  for (final key in [...keys, 'items', 'value', 'data']) {
    final raw = res[key];
    if (raw is List) return raw.whereType<Map<String, dynamic>>().toList();
  }
  return const <Map<String, dynamic>>[];
}

class NoticesScreen extends ConsumerStatefulWidget {
  const NoticesScreen({super.key});

  @override
  ConsumerState<NoticesScreen> createState() => _NoticesScreenState();
}

class _NoticesScreenState extends ConsumerState<NoticesScreen> {
  final _search = TextEditingController();
  List<NoticeModel> _notices = [];
  String _category = 'all';
  bool _loading = true;
  bool _acting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final res = await ref.read(apiClientProvider).get('/api/v1/notices');
      if (!mounted) return;
      final items = _extractList(res, const ['notices', 'results']);
      setState(() {
        _notices = items.map(NoticeModel.fromJson).toList()
          ..sort((a, b) => (b.pinned ? 1 : 0).compareTo(a.pinned ? 1 : 0));
        _loading = false;
      });
    } on Failure catch (e) {
      if (!mounted) return;
      setState(() { _error = e.message; _loading = false; });
    } catch (e) {
      if (!mounted) return;
      setState(() { _error = 'Could not load notices: $e'; _loading = false; });
    }
  }

  Future<void> _notify(String message) async {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _archive(NoticeModel notice) async {
    setState(() => _acting = true);
    try {
      await ref.read(apiClientProvider).post('/api/v1/notices/${notice.id}/archive', const {});
      await _notify('Archived: ${notice.title}');
      await _load();
    } on Failure catch (e) {
      await _notify(e.message);
    } catch (e) {
      await _notify('Archive failed: $e');
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  Future<bool> _publish(Map<String, dynamic> body) async {
    setState(() => _acting = true);
    try {
      await ref.read(apiClientProvider).post('/api/v1/notices', body);
      await _notify('Notice published');
      await _load();
      return true;
    } on Failure catch (e) {
      await _notify(e.message);
      return false;
    } catch (e) {
      await _notify('Publish failed: $e');
      return false;
    } finally {
      if (mounted) setState(() => _acting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final role = ref.watch(authControllerProvider).user?.role;
    final canCreate = role == AppRole.admin || role == AppRole.hod || role == AppRole.staff;
    final canArchive = role == AppRole.admin || role == AppRole.hod;
    final q = _search.text.trim().toLowerCase();
    final visible = _notices.where((n) {
      final matchesCategory = _category == 'all' || n.category == _category;
      final matchesQuery = q.isEmpty ||
          n.title.toLowerCase().contains(q) ||
          n.body.toLowerCase().contains(q) ||
          n.category.toLowerCase().contains(q);
      return matchesCategory && matchesQuery;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Notices',
          subtitle: 'Official announcements with category, pin and expiry controls',
          trailing: canCreate
              ? FilledButton.icon(
                  onPressed: _acting
                      ? null
                      : () => showModalBottomSheet<bool>(
                            context: context,
                            isScrollControlled: true,
                            builder: (_) => _NoticeCreateSheet(
                              role: role!, acting: _acting, onSubmit: _publish,
                            ),
                          ),
                  icon: const Icon(Icons.add),
                  label: const Text('New notice'),
                )
              : null,
        ),
        if (_loading)
          const Expanded(child: LoadingView(message: 'Loading notices…'))
        else if (_error != null)
          Expanded(child: ErrorView(message: _error!, onRetry: _load))
        else ...[
          _metricsStrip(context, _notices),
          const SizedBox(height: 14),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Search notices by title, body or category',
              prefixIcon: Icon(Icons.search),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: _categories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final category = _categories[i];
                return ChoiceChip(
                  label: Text(category == 'all' ? 'All' : category.replaceAll('_', ' ')),
                  selected: _category == category,
                  onSelected: (selected) {
                    if (selected) setState(() => _category = category);
                  },
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: visible.isEmpty
                ? const EmptyView(
                    title: 'No notices found',
                    subtitle: 'Adjust the search or category filter.',
                    icon: Icons.campaign_outlined,
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.only(bottom: 24),
                      itemCount: visible.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) => _NoticeCard(
                        notice: visible[i],
                        canArchive: canArchive,
                        acting: _acting,
                        onArchive: () => _archive(visible[i]),
                      ),
                    ),
                  ),
          ),
        ],
      ],
    );
  }
}

Widget _metricsStrip(BuildContext context, List<NoticeModel> notices) {
  final now = DateTime.now();
  final pinned = notices.where((n) => n.pinned).length;
  final active = notices.where((n) {
    final exp = DateTime.tryParse(n.expiresAt ?? '');
    return exp == null || exp.isAfter(now);
  }).length;
  final cards = [
    MetricCard(label: 'Total notices', value: '${notices.length}', icon: Icons.campaign_outlined),
    MetricCard(label: 'Pinned', value: '$pinned', icon: Icons.push_pin_outlined),
    MetricCard(label: 'Currently active', value: '$active', icon: Icons.schedule_outlined),
  ];
  final columns = context.screenSize == ScreenSize.compact ? 1 : 3;
  return GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns, crossAxisSpacing: 12, mainAxisSpacing: 12,
      childAspectRatio: columns == 1 ? 2.2 : 1.5,
    ),
    itemCount: cards.length,
    itemBuilder: (_, i) => cards[i],
  );
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.notice, required this.canArchive,
      required this.acting, required this.onArchive});
  final NoticeModel notice;
  final bool canArchive;
  final bool acting;
  final VoidCallback onArchive;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final expiry = DateTime.tryParse(notice.expiresAt ?? '');
    final expired = expiry != null && !expiry.isAfter(DateTime.now());
    final chips = <Widget>[
      if (notice.pinned) Chip(
        label: const Text('PINNED'), visualDensity: VisualDensity.compact,
        avatar: Icon(Icons.push_pin, size: 14, color: scheme.primary)),
      Chip(label: Text(notice.category.replaceAll('_', ' ').toUpperCase()),
          visualDensity: VisualDensity.compact),
      Chip(label: Text(notice.departmentId == null
          ? 'INSTITUTION-WIDE' : 'Dept ${notice.departmentId}'),
          visualDensity: VisualDensity.compact),
      if (expiry != null) Chip(
        label: Text(expired ? 'EXPIRED' : 'Expires ${expiry.toLocal().toString().split('.').first}'),
        visualDensity: VisualDensity.compact,
        backgroundColor: expired ? scheme.errorContainer : null),
    ];
    return Card(child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 6, children: chips),
        const SizedBox(height: 10),
        Text(notice.title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        Text(notice.body, style: Theme.of(context).textTheme.bodyMedium),
        if (notice.attachments.isNotEmpty) ...[
          const SizedBox(height: 10),
          Wrap(spacing: 8, children: notice.attachments.map((a) {
            final name = (a['fileName'] ?? a['name'] ?? a['url'] ?? 'Attachment').toString();
            return ActionChip(
              avatar: const Icon(Icons.attach_file, size: 15),
              label: Text(name, overflow: TextOverflow.ellipsis),
              onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('Attachment indexed: $name'))));
          }).toList()),
        ],
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
          Text('Published ${notice.publishedAt}', style: Theme.of(context).textTheme.bodySmall),
          if (canArchive) TextButton.icon(
            onPressed: acting ? null : onArchive,
            icon: const Icon(Icons.archive_outlined, size: 18),
            label: const Text('Archive')),
        ]),
      ]),
    ));
  }
}

class _NoticeCreateSheet extends StatefulWidget {
  const _NoticeCreateSheet({required this.role, required this.acting, required this.onSubmit});
  final AppRole role;
  final bool acting;
  final Future<bool> Function(Map<String, dynamic>) onSubmit;

  @override
  State<_NoticeCreateSheet> createState() => _NoticeCreateSheetState();
}

class _NoticeCreateSheetState extends State<_NoticeCreateSheet> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _body = TextEditingController();
  String _category = 'general';
  bool _pinned = false;
  bool _institutionWide = true;
  String _department = 'IT';
  DateTime? _expiresAt;

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context, initialDate: _expiresAt ?? now.add(const Duration(days: 7)),
      firstDate: now, lastDate: now.add(const Duration(days: 365)));
    if (picked != null && mounted) setState(() => _expiresAt = picked);
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final payload = <String, dynamic>{
      'title': _title.text.trim(), 'body': _body.text.trim(),
      'category': _category, 'pinned': _pinned,
      if (_expiresAt != null) 'expiresAt': _expiresAt!.toIso8601String(),
      if (widget.role == AppRole.admin && !_institutionWide) 'departmentId': _department,
    };
    if (await widget.onSubmit(payload) && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(context.pagePadding, 20, context.pagePadding,
          20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(child: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Publish notice', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 14),
          TextFormField(controller: _title,
            decoration: const InputDecoration(labelText: 'Title'),
            validator: (v) => InputValidators.required(v, 'Title', min: 3, max: 200)),
          const SizedBox(height: 12),
          TextFormField(controller: _body, maxLines: 5,
            decoration: const InputDecoration(labelText: 'Body'),
            validator: (v) => InputValidators.required(v, 'Body', min: 5, max: 4000)),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(value: _category,
            decoration: const InputDecoration(labelText: 'Category'),
            items: _categories.where((c) => c != 'all')
                .map((c) => DropdownMenuItem(value: c,
                    child: Text(c.replaceAll('_', ' ')))).toList(),
            onChanged: (v) => setState(() => _category = v ?? 'general')),
          SwitchListTile(value: _pinned, title: const Text('Pin to top'),
            onChanged: (v) => setState(() => _pinned = v)),
          if (widget.role == AppRole.admin) ...[
            SwitchListTile(value: _institutionWide,
              title: const Text('Institution-wide (all departments)'),
              onChanged: (v) => setState(() => _institutionWide = v)),
            if (!_institutionWide) DropdownButtonFormField<String>(value: _department,
              decoration: const InputDecoration(labelText: 'Department'),
              items: _departments.map((d) => DropdownMenuItem(value: d, child: Text(d))).toList(),
              onChanged: (v) => setState(() => _department = v ?? 'IT')),
          ],
          Row(children: [
            Expanded(child: Text(_expiresAt == null ? 'No expiry date'
                : 'Expires ${_expiresAt!.toLocal().toString().split(' ').first}')),
            TextButton.icon(onPressed: _pickExpiry,
              icon: const Icon(Icons.event), label: const Text('Pick expiry')),
            if (_expiresAt != null) IconButton(
              onPressed: () => setState(() => _expiresAt = null),
              icon: const Icon(Icons.clear), tooltip: 'Clear expiry'),
          ]),
          const SizedBox(height: 12),
          FilledButton(onPressed: widget.acting ? null : _submit,
            child: Text(widget.acting ? 'Publishing…' : 'Publish notice')),
        ]),
      )),
    );
  }
}
