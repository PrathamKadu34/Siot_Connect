import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_strings.dart';
import '../../state/data_providers.dart';

class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        const SectionHeader(
          title: 'Help & support',
          subtitle: 'Institutional guidance for SIOT CONNECT',
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(AppStrings.institution, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                Text(
                  'For account activation, password recovery, or department access issues, '
                  "contact your Head of Department or the Principal's office.",
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 8),
                Text(
                  'Do not share your password or verification codes. SIOT CONNECT staff will '
                  'never ask you to disclose your password.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Card(
          child: Column(
            children: [
              ExpansionTile(
                iconColor: Colors.blue,
                title: Text('How do I activate my account?'),
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      'Use "Register as HOD, Staff or Student" on the sign-in screen with '
                      'correct department and enrollment details. Your HOD or authorized staff '
                      'member must approve it before you can sign in. HOD accounts are approved '
                      'by the Principal.',
                    ),
                  ),
                ],
              ),
              ExpansionTile(
                iconColor: Colors.blue,
                title: Text('Why can I only see one department?'),
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      'Department isolation protects private academic and student records. '
                      'Your department is bound to your account on the server, not chosen at login.',
                    ),
                  ),
                ],
              ),
              ExpansionTile(
                iconColor: Colors.blue,
                title: Text('What works while offline?'),
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(
                      'Cached profile and previously downloaded academic material (Phase 6) '
                      'can be read offline. Attendance, submissions and approvals are never '
                      'confirmed until the server verifies them.',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _DepartmentsReference(),
      ],
    );
  }
}

class _DepartmentsReference extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final meta = ref.watch(metaProvider);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Departments', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 10),
            meta.when(
              loading: () => const LinearProgressIndicator(),
              error: (e, _) => Text('Could not load departments: $e'),
              data: (departments) => Column(
                children: departments
                    .map((d) => ListTile(
                          dense: true,
                          leading: CircleAvatar(
                              radius: 16,
                              child: Text(d.code, style: const TextStyle(fontSize: 11))),
                          title: Text(d.name),
                        ))
                    .toList(),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
