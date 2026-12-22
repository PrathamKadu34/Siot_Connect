import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/user_account.dart';
import '../../state/data_providers.dart';
import '../common/ui_states.dart';

/// Server-scoped account directory (Admin: all, HOD/Staff: own department).
class UserDirectoryScreen extends ConsumerStatefulWidget {
  const UserDirectoryScreen({super.key});

  @override
  ConsumerState<UserDirectoryScreen> createState() => _UserDirectoryScreenState();
}

class _UserDirectoryScreenState extends ConsumerState<UserDirectoryScreen> {
  final _search = TextEditingController();
  String _statusFilter = 'all';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final directory = ref.watch(directoryProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'Account directory',
          subtitle: 'Department visibility is enforced by the server from your signed session',
        ),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _search,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  hintText: 'Search name or email',
                  prefixIcon: Icon(Icons.search),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 12),
            DropdownButtonFormBox(
              value: _statusFilter,
              onChanged: (value) => setState(() => _statusFilter = value ?? 'all'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: directory.when(
            loading: () => const LoadingView(message: 'Loading accounts…'),
            error: (e, _) => ErrorView(
              message: 'Unable to load directory. $e',
              onRetry: () => ref.invalidate(directoryProvider),
            ),
            data: (accounts) {
              final q = _search.text.trim().toLowerCase();
              final filtered = accounts.where((a) {
                final matchesQuery = q.isEmpty ||
                    a.fullName.toLowerCase().contains(q) ||
                    a.email.toLowerCase().contains(q);
                final matchesStatus = _statusFilter == 'all' || a.status == _statusFilter;
                return matchesQuery && matchesStatus;
              }).toList();
              if (filtered.isEmpty) {
                return const EmptyView(
                  title: 'No matching accounts',
                  subtitle: 'Try a different search or status filter.',
                );
              }
              return RefreshIndicator(
                onRefresh: () async => ref.invalidate(directoryProvider),
                child: ListView.separated(
                  itemCount: filtered.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, i) => _AccountTile(account: filtered[i]),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class DropdownButtonFormBox extends StatelessWidget {
  const DropdownButtonFormBox({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final String value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: DropdownButtonFormField<String>(
        value: value,
        decoration: const InputDecoration(
          labelText: 'Status',
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          isDense: true,
        ),
        items: const [
          DropdownMenuItem(value: 'all', child: Text('All')),
          DropdownMenuItem(value: 'active', child: Text('Active')),
          DropdownMenuItem(value: 'pending', child: Text('Pending')),
          DropdownMenuItem(value: 'rejected', child: Text('Rejected')),
          DropdownMenuItem(value: 'suspended', child: Text('Suspended')),
        ],
        onChanged: onChanged,
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account});

  final UserAccount account;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final statusColor = switch (account.status) {
      'active' => scheme.primary,
      'pending' => scheme.tertiary,
      'rejected' || 'suspended' => scheme.error,
      _ => scheme.outline,
    };
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: scheme.secondary.withOpacity(0.14),
          child: Text(
            account.fullName.isEmpty
                ? '?'
                : account.fullName
                    .split(RegExp(r'\s+'))
                    .where((s) => s.isNotEmpty)
                    .map((s) => s[0])
                    .take(2)
                    .join()
                    .toUpperCase(),
            style: TextStyle(color: scheme.secondary, fontWeight: FontWeight.w700),
          ),
        ),
        title: Text(account.fullName),
        subtitle: Text('${account.email}  •  ${account.departmentLabel}'),
        trailing: Wrap(
          spacing: 8,
          crossAxisSpacing: 8,
          children: [
            Chip(
              label: Text(account.role.label),
              visualDensity: VisualDensity.compact,
            ),
            Chip(
              label: Text(account.status.toUpperCase()),
              visualDensity: VisualDensity.compact,
              avatar: Icon(Icons.circle, size: 8, color: statusColor),
            ),
          ],
        ),
        isThreeLine: false,
      ),
    );
  }
}
