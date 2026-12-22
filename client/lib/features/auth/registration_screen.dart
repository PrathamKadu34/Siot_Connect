import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/breakpoints.dart';
import '../../core/validation/input_validators.dart';
import '../../domain/entities/department.dart';
import '../../domain/entities/role.dart';
import '../../navigation/route_paths.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';
import '../common/ui_states.dart';

/// Account self-registration for HOD, Staff and Student roles only.
/// The Principal account is provisioned through a secure one-time bootstrap.
class RegistrationScreen extends ConsumerStatefulWidget {
  const RegistrationScreen({super.key, this.initialRole});

  /// Restricted to 'hod', 'staff' or 'student'; 'admin' is never accepted.
  final String? initialRole;

  @override
  ConsumerState<RegistrationScreen> createState() => _RegistrationScreenState();
}

class _RegistrationScreenState extends ConsumerState<RegistrationScreen> {
  static const Map<String, String> _roles = <String, String>{
    'hod': 'Head of Department',
    'staff': 'Faculty / Staff',
    'student': 'Student',
  };

  final _formKey = GlobalKey<FormState>();
  final _fullName = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _enrollment = TextEditingController();
  final _employeeCode = TextEditingController();
  final _phone = TextEditingController();

  late String _role = _roles.containsKey(widget.initialRole) ? widget.initialRole! : 'student';
  String _departmentId = Department.all.first.code;
  bool _obscure = true;
  bool _submitting = false;
  String? _error;
  Map<String, dynamic>? _pending;

  @override
  void dispose() {
    _fullName.dispose();
    _email.dispose();
    _password.dispose();
    _enrollment.dispose();
    _employeeCode.dispose();
    _phone.dispose();
    super.dispose();
  }

  String? _validatePhone(String? value) {
    final v = value?.trim() ?? '';
    final base = InputValidators.required(v, 'Phone number', min: 10, max: 15);
    if (base != null) return base;
    return RegExp(r'^[0-9+\-\s]+$').hasMatch(v) ? null : 'Use digits, spaces, + or - only';
  }

  Future<void> _submit() async {
    if (_submitting || !(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final ApiClient api = ref.read(apiClientProvider);
    final body = <String, dynamic>{
      'fullName': _fullName.text.trim(),
      'email': _email.text.trim().toLowerCase(),
      'password': _password.text,
      'departmentId': _departmentId,
      'phone': _phone.text.trim(),
    };
    if (_role == 'student') body['enrollmentNumber'] = _enrollment.text.trim();
    if (_role == 'staff') body['employeeCode'] = _employeeCode.text.trim();
    try {
      final data = await api.post('/api/v1/auth/register/$_role', body);
      if (!mounted) return;
      setState(() => _pending = data);
    } on Failure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on Exception catch (e) {
      if (mounted) setState(() => _error = 'Could not submit registration: $e');
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(context.pagePadding).copyWith(top: context.pagePadding + 12),
          child: context.constrainedContent(
            pending != null ? _Confirmation(data: pending) : _buildRegistration(context),
          ),
        ),
      ),
    );
  }

  Widget _buildRegistration(BuildContext context) {
    final form = Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Request an account', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 6),
              Text('New accounts start as pending and require approval.',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 20),
              DropdownButtonFormField<String>(
                value: _role,
                decoration: const InputDecoration(
                  labelText: 'Role',
                  prefixIcon: Icon(Icons.badge_outlined),
                ),
                items: _roles.entries
                    .map((e) => DropdownMenuItem(value: e.key, child: Text(e.value)))
                    .toList(),
                onChanged: (v) => setState(() => _role = v ?? 'student'),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.lock_outline,
                        size: 18, color: Theme.of(context).colorScheme.onSecondaryContainer),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'The Principal account is provisioned securely via the one-time '
                        'system bootstrap and cannot be self-registered.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSecondaryContainer),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              TextFormField(
                controller: _fullName,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Full name',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                validator: (v) => InputValidators.required(v, 'Full name', min: 2, max: 120),
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autocorrect: false,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Institutional email',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: InputValidators.email,
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: _departmentId,
                decoration: const InputDecoration(
                  labelText: 'Department',
                  prefixIcon: Icon(Icons.account_tree_outlined),
                ),
                items: Department.all
                    .map((d) => DropdownMenuItem(
                          value: d.code,
                          child: Text('${d.code} — ${d.name}'),
                        ))
                    .toList(),
                onChanged: (v) => setState(() => _departmentId = v ?? Department.all.first.code),
              ),
              const SizedBox(height: 14),
              if (_role == 'student') ...[
                TextFormField(
                  controller: _enrollment,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Enrollment number',
                    prefixIcon: Icon(Icons.numbers),
                  ),
                  validator: (v) =>
                      InputValidators.required(v, 'Enrollment number', min: 4, max: 40),
                ),
                const SizedBox(height: 14),
              ],
              if (_role == 'staff') ...[
                TextFormField(
                  controller: _employeeCode,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Employee code',
                    prefixIcon: Icon(Icons.badge),
                  ),
                  validator: (v) =>
                      InputValidators.required(v, 'Employee code', min: 3, max: 40),
                ),
                const SizedBox(height: 14),
              ],
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Phone number',
                  prefixIcon: Icon(Icons.phone_outlined),
                ),
                validator: _validatePhone,
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: _obscure,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  helperText: 'At least 12 characters with upper, lower, digit and symbol',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: _obscure ? 'Show password' : 'Hide password',
                    icon: Icon(_obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
                validator: InputValidators.password,
              ),
              const SizedBox(height: 20),
              if (_submitting) const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: LoadingView(message: 'Submitting registration…'),
              ),
              if (_error != null) ...[
                ErrorView(message: _error!, onRetry: _submit),
                const SizedBox(height: 12),
              ],
              FilledButton(
                onPressed: _submitting ? null : _submit,
                child: const Text('Submit registration'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => context.go(RoutePaths.login),
                child: const Text('Already have an account? Sign in'),
              ),
            ],
          ),
        ),
      ),
    );
    if (context.screenSize != ScreenSize.expanded) return form;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Expanded(child: _InformationPanel()),
        const SizedBox(width: 32),
        Expanded(child: form),
      ],
    );
  }
}

class _InformationPanel extends StatelessWidget {
  const _InformationPanel();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(28),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.person_add_alt_1, size: 48, color: scheme.onPrimary),
          const SizedBox(height: 16),
          Text('SIOT CONNECT 2.0',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(color: scheme.onPrimary)),
          const SizedBox(height: 10),
          Text(
            'Register as an HOD, Faculty/Staff member or Student. Your request is '
            'reviewed by your HOD or the Principal before the account becomes active.',
            style: TextStyle(color: scheme.onPrimary.withOpacity(0.88)),
          ),
          const SizedBox(height: 20),
          Text('What happens next', style: TextStyle(color: scheme.onPrimary,
              fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          ...const [
            '1. Submit your institutional details and a strong password.',
            '2. Your account status is set to pending by the server.',
            '3. Once approved, sign in with your institutional email.',
          ].map((step) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(step, style: TextStyle(color: scheme.onPrimary.withOpacity(0.85))),
              )),
        ],
      ),
    );
  }
}

class _Confirmation extends StatelessWidget {
  const _Confirmation({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final status = (data['status'] as String?) ?? 'pending';
    final email = (data['email'] as String?) ?? 'Your institutional email';
    final role = (data['role'] as String?) ?? 'Requested role';
    final department = (data['departmentId'] as String?) ?? 'Requested department';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(
          title: 'Registration submitted',
          subtitle: 'Your request has been recorded by the server and is awaiting review.',
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.hourglass_top, size: 56,
                    color: Theme.of(context).colorScheme.tertiary),
                const SizedBox(height: 14),
                Text('Pending approval', style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 16),
                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: context.screenSize == ScreenSize.compact ? 1 : 2,
                  crossAxisSpacing: 14,
                  mainAxisSpacing: 14,
                  childAspectRatio: 2.1,
                  children: [
                    MetricCard(label: 'Account status', value: status,
                        icon: Icons.pending_actions_outlined),
                    MetricCard(label: 'Requested role', value: role, icon: Icons.badge_outlined),
                    MetricCard(label: 'Department', value: department,
                        icon: Icons.account_tree_outlined),
                    MetricCard(label: 'Email', value: email, icon: Icons.mail_outline),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  'An HOD or the Principal will review your request. You cannot sign in '
                  'until your account is active. Contact your department office if you '
                  'need to correct a submitted detail.',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => context.go(RoutePaths.login),
                  child: const Text('Back to sign in'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
