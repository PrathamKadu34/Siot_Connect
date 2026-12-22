import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../core/responsive/breakpoints.dart';
import '../../domain/entities/role.dart';
import '../../domain/entities/user_account.dart';
import '../../state/auth_controller.dart';
import '../../state/data_providers.dart';
import '../common/ui_states.dart';

/// Role-aware dashboard. Displays only real values from authenticated API calls;
/// no fabricated analytics are shown for modules not yet implemented.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user;
    final meta = ref.watch(metaProvider);
    final canViewDirectory = user != null &&
        (user.role == AppRole.admin ||
            user.role == AppRole.hod ||
            user.role == AppRole.staff);
    final directory = canViewDirectory
        ? ref.watch(directoryProvider)
        : const AsyncValue<List<UserAccount>>.data([]);

    if (user == null) return const LoadingView();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(metaProvider);
        if (canViewDirectory) ref.invalidate(directoryProvider);
      },
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          _WelcomeHeader(user: user, meta: meta),
          const SizedBox(height: 20),
          _MetricsGrid(user: user, meta: meta, directory: directory),
          const SizedBox(height: 24),
          const SectionHeader(
            title: 'Institutional information',
            subtitle: 'Verified reference data from the SIOT CONNECT API',
          ),
          _InstitutionCard(
            meta: meta,
            onRetry: () => ref.invalidate(metaProvider),
          ),
          const SizedBox(height: 24),
          const SectionHeader(
            title: 'Access & scope',
            subtitle: 'Permissions and department visibility enforced on the server',
          ),
          _RolloutCard(role: user.role),
        ],
      ),
    );
  }
}

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({required this.user, required this.meta});

  final UserAccount user;
  final AsyncValue<List<Department>> meta;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Welcome back', style: TextStyle(color: scheme.onPrimary.withOpacity(0.8))),
          const SizedBox(height: 6),
          Text(user.fullName,
              style: Theme.of(context)
                  .textTheme
                  .headlineMedium
                  ?.copyWith(color: scheme.onPrimary)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HeaderChip(icon: Icons.badge_outlined, label: user.role.label),
              _HeaderChip(icon: Icons.business_outlined, label: user.departmentLabel),
              _HeaderChip(icon: Icons.verified_user_outlined, label: 'Active session'),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeaderChip extends StatelessWidget {
  const _HeaderChip({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.14),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: Colors.white),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
      ),
    );
  }
}

class _MetricsGrid extends StatelessWidget {
  const _MetricsGrid({
    required this.user,
    required this.meta,
    required this.directory,
  });

  final UserAccount user;
  final AsyncValue<List<Department>> meta;
  final AsyncValue<List<UserAccount>> directory;

  @override
  Widget build(BuildContext context) {
    final departments = meta.value?.length.toString() ?? '—';
    final users = directory.value;
    final totalUsers = users?.length.toString() ?? '—';
    final pending = users?.where((u) => u.status == 'pending').length.toString() ?? '—';
    final active = users?.where((u) => u.status == 'active').length.toString() ?? '—';

    final cards = <MetricCard>[
      MetricCard(
        label: 'Departments',
        value: departments,
        icon: Icons.account_tree_outlined,
        caption: 'IT · CS · CE · ME · AE',
      ),
      if (user.role == AppRole.admin) ...[
        MetricCard(label: 'Accounts in system', value: totalUsers, icon: Icons.people_outline),
        MetricCard(label: 'Pending approvals', value: pending, icon: Icons.pending_actions_outlined),
        MetricCard(label: 'Active accounts', value: active, icon: Icons.verified_outlined),
      ] else if (user.role == AppRole.hod || user.role == AppRole.staff) ...[
        MetricCard(
          label: 'Visible accounts',
          value: totalUsers,
          icon: Icons.people_outline,
          caption: 'Scoped to your department by the server',
        ),
        MetricCard(
          label: 'Pending approvals',
          value: pending,
          icon: Icons.pending_actions_outlined,
          caption: user.role == AppRole.hod ? 'Staff & student requests' : 'Student requests',
        ),
      ] else ...[
        MetricCard(
          label: 'Account status',
          value: user.status,
          icon: Icons.verified_user_outlined,
          caption: 'Department: ${user.departmentLabel}',
        ),
        MetricCard(
          label: 'Attendance QR',
          value: 'Ready',
          icon: Icons.qr_code_scanner,
          caption: 'Scan faculty-generated QR in the Attendance tab',
        ),
      ],
    ];

    final columns = context.screenSize == ScreenSize.compact
        ? 1
        : (context.screenSize == ScreenSize.medium ? 2 : (cards.length > 3 ? 2 : 3));

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: columns == 1 ? 1.6 : 1.35,
      ),
      itemCount: cards.length,
      itemBuilder: (_, i) => cards[i],
    );
  }
}

class _InstitutionCard extends StatelessWidget {
  const _InstitutionCard({required this.meta, required this.onRetry});

  final AsyncValue<List<Department>> meta;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: meta.when(
          loading: () => const Padding(
            padding: EdgeInsets.all(12),
            child: LinearProgressIndicator(),
          ),
          error: (e, _) => ErrorView(
            message: 'Could not load institutional metadata. $e',
            onRetry: onRetry,
          ),
          data: (departments) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppStrings.institution, style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              Text(AppStrings.mission, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: departments
                    .map((d) => Chip(
                          label: Text('${d.code} · ${d.name}'),
                          avatar: const Icon(Icons.school_outlined, size: 16),
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RolloutCard extends StatelessWidget {
  const _RolloutCard({required this.role});

  final AppRole role;

  @override
  Widget build(BuildContext context) {
    final capabilities = <String>[
      'QR attendance, notices, assignments, Learning Hub, campus map and complaints',
      'In-app notifications, role analytics, certificates and offline read cache',
      'Department isolation enforced on every API request from your signed token',
    ];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Your role: ${role.label}', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 6),
            Text('Access scope: ${_scopeLabel(role)}',
                style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 14),
            ...capabilities.map((item) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check_circle_outline,
                          size: 18,
                          color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(child: Text(item, style: Theme.of(context).textTheme.bodySmall)),
                    ],
                  ),
                )),
          ],
        ),
      ),
    );
  }

  String _scopeLabel(AppRole role) {
    return switch (role) {
      AppRole.admin => 'Institution-wide (all five departments)',
      AppRole.hod => 'Assigned department only',
      AppRole.staff => 'Assigned department, subjects and classes',
      AppRole.student => 'Own records within assigned department',
    };
  }
}
