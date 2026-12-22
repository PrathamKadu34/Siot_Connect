import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/breakpoints.dart';
import '../../core/validation/input_validators.dart';
import '../../data/models/campus_models.dart';
import '../../domain/entities/department.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';
import '../common/ui_states.dart';

/// Review queue for pending HOD, Staff and Student registrations.
class ApprovalScreen extends ConsumerStatefulWidget {
  const ApprovalScreen({super.key});

  @override
  ConsumerState<ApprovalScreen> createState() => _ApprovalScreenState();
}

class _ApprovalScreenState extends ConsumerState<ApprovalScreen> {
  List<ApprovalRequestModel> _requests = <ApprovalRequestModel>[];
  bool _loading = false;
  String? _loadError;
  String? _actionError;
  String? _feedback;
  String? _busyId;
  ApprovalRequestModel? _failedRequest;
  String? _failedDecision;
  Map<String, dynamic>? _failedBody;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  List<Map<String, dynamic>> _extractList(Map<String, dynamic> data) {
    for (final key in const ['items', 'requests', 'approvals', 'pending', 'value']) {
      final value = data[key];
      if (value is List<dynamic>) return value.cast<Map<String, dynamic>>();
    }
    return <Map<String, dynamic>>[];
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final ApiClient api = ref.read(apiClientProvider);
      final data = await api.get('/api/v1/approvals');
      final parsed = _extractList(data)
          .map((m) {
            try {
              return ApprovalRequestModel.fromJson(m);
            } on FormatException {
              return null;
            } on TypeError {
              return null;
            }
          })
          .whereType<ApprovalRequestModel>()
          .where((r) => r.status.toLowerCase() == 'pending')
          .toList(growable: false);
      if (!mounted) return;
      setState(() => _requests = parsed);
    } on Failure catch (e) {
      if (mounted) setState(() => _loadError = e.message);
    } on Exception catch (e) {
      if (mounted) setState(() => _loadError = 'Could not load approvals: $e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _decide(
    ApprovalRequestModel request,
    String decision, [
    Map<String, dynamic>? body,
  ]) async {
    setState(() {
      _busyId = request.id;
      _actionError = null;
      _feedback = null;
      _failedRequest = request;
      _failedDecision = decision;
      _failedBody = body;
    });
    try {
      final ApiClient api = ref.read(apiClientProvider);
      final data = await api.post('/api/v1/approvals/${request.id}/$decision',
          body ?? <String, dynamic>{});
      if (!mounted) return;
      setState(() => _feedback = (data['message'] as String?) ??
          '${request.fullName} ${decision == 'approve' ? 'approved' : 'rejected'}.');
      await _load();
      if (mounted) {
        setState(() {
          _failedRequest = null;
          _failedDecision = null;
          _failedBody = null;
        });
      }
    } on Failure catch (e) {
      if (mounted) setState(() => _actionError = e.message);
    } on Exception catch (e) {
      if (mounted) setState(() => _actionError = 'Decision failed: $e');
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _retryDecision() async {
    final request = _failedRequest;
    final decision = _failedDecision;
    if (request == null || decision == null) return;
    await _decide(request, decision, _failedBody);
  }

  Future<void> _confirmReject(ApprovalRequestModel request) async {
    final reason = TextEditingController();
    final formKey = GlobalKey<FormState>();
    String? reasonText;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Reject ${request.fullName}?'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('A reason is required and recorded in the audit trail.',
                  style: Theme.of(dialogContext).textTheme.bodySmall),
              const SizedBox(height: 14),
              TextFormField(
                controller: reason,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Rejection reason',
                  border: OutlineInputBorder(),
                ),
                validator: (v) =>
                    InputValidators.required(v, 'Rejection reason', min: 5, max: 500),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (!(formKey.currentState?.validate() ?? false)) return;
              reasonText = reason.text.trim();
              Navigator.of(dialogContext).pop(true);
            },
            child: const Text('Reject request'),
          ),
        ],
      ),
    );
    reason.dispose();
    if (confirmed == true && reasonText != null && mounted) {
      await _decide(request, 'reject', <String, dynamic>{'reason': reasonText});
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.all(context.pagePadding),
      child: context.constrainedContent(
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SectionHeader(
              title: 'Pending approvals',
              subtitle: 'Registration requests are scoped to your authority by the server',
              trailing: IconButton(
                tooltip: 'Refresh approvals',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh),
              ),
            ),
            if (_feedback != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(_feedback!, style: TextStyle(color: scheme.onPrimaryContainer)),
                ),
              ),
            if (_actionError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: ErrorView(message: _actionError!, onRetry: _retryDecision),
              ),
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: MetricCard(
                label: 'Awaiting review',
                value: _loading ? '—' : '${_requests.length}',
                icon: Icons.pending_actions_outlined,
                caption: 'Approve or reject with a mandatory reason',
              ),
            ),
            Expanded(
              child: _loading
                  ? const LoadingView(message: 'Loading approval requests…')
                  : _loadError != null
                      ? ErrorView(message: _loadError!, onRetry: _load)
                      : _requests.isEmpty
                          ? const EmptyView(
                              title: 'No pending requests',
                              subtitle: 'New HOD, staff and student registrations will appear here.',
                              icon: Icons.verified_outlined,
                            )
                          : RefreshIndicator(
                              onRefresh: _load,
                              child: _buildList(context),
                            ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildList(BuildContext context) {
    final grid = context.screenSize != ScreenSize.compact;
    return grid
        ? GridView.builder(
            padding: const EdgeInsets.only(bottom: 16),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: context.screenSize == ScreenSize.expanded ? 2 : 1,
              mainAxisExtent: 236,
              crossAxisSpacing: 14,
              mainAxisSpacing: 14,
            ),
            itemCount: _requests.length,
            itemBuilder: (_, i) => _RequestCard(
              request: _requests[i],
              busy: _busyId == _requests[i].id,
              onApprove: () => _decide(_requests[i], 'approve'),
              onReject: () => _confirmReject(_requests[i]),
            ),
          )
        : ListView.separated(
            padding: const EdgeInsets.only(bottom: 16),
            itemCount: _requests.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (_, i) => _RequestCard(
              request: _requests[i],
              busy: _busyId == _requests[i].id,
              onApprove: () => _decide(_requests[i], 'approve'),
              onReject: () => _confirmReject(_requests[i]),
            ),
          );
  }
}

class _RequestCard extends StatelessWidget {
  const _RequestCard({
    required this.request,
    required this.busy,
    required this.onApprove,
    required this.onReject,
  });

  final ApprovalRequestModel request;
  final bool busy;
  final VoidCallback onApprove;
  final VoidCallback onReject;

  String _departmentLabel(String code) {
    for (final d in Department.all) {
      if (d.code == code) return '${d.code} — ${d.name}';
    }
    return code;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  backgroundColor: scheme.secondaryContainer,
                  child: Icon(Icons.person_outline, color: scheme.onSecondaryContainer),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(request.fullName,
                          style: Theme.of(context).textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      Text(request.email,
                          style: Theme.of(context).textTheme.bodySmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ],
                  ),
                ),
                Chip(
                  label: Text(request.role.toUpperCase()),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _Info(text: 'Department: ${_departmentLabel(request.departmentId)}',
                    icon: Icons.account_tree_outlined),
                if (request.enrollmentNumber != null &&
                    request.enrollmentNumber!.isNotEmpty)
                  _Info(text: 'Enrollment: ${request.enrollmentNumber}',
                      icon: Icons.numbers),
                if (request.createdAt != null && request.createdAt!.isNotEmpty)
                  _Info(text: 'Requested: ${request.createdAt}', icon: Icons.schedule),
              ],
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: busy ? null : onReject,
                    icon: const Icon(Icons.close),
                    label: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: busy ? null : onApprove,
                    icon: busy
                        ? const SizedBox(
                            height: 16,
                            width: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check),
                    label: const Text('Approve'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Info extends StatelessWidget {
  const _Info({required this.text, required this.icon});

  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: Theme.of(context).colorScheme.outline),
        const SizedBox(width: 6),
        Text(text, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
