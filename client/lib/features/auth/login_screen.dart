import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_strings.dart';
import '../../core/responsive/breakpoints.dart';
import '../../core/validation/input_validators.dart';
import '../../navigation/route_paths.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _obscure = true;
  bool _submitting = false;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _submitting) return;
    setState(() => _submitting = true);
    final ok = await ref.read(authControllerProvider.notifier).login(
          email: _email.text.trim(),
          password: _password.text,
        );
    if (!mounted) return;
    setState(() => _submitting = false);
    if (ok) {
      ref.read(authRefreshNotifierProvider).value++;
      context.go(RoutePaths.dashboard);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authControllerProvider);
    final online = ref.watch(isOnlineProvider).value ?? true;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(context.isCompact ? 20 : 40),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1080),
              child: context.screenSize == ScreenSize.expanded
                  ? Row(
                      children: [
                        const Expanded(child: _BrandPanel()),
                        const SizedBox(width: 48),
                        Expanded(child: _LoginForm(
                          formKey: _formKey,
                          email: _email,
                          password: _password,
                          obscure: _obscure,
                          submitting: _submitting,
                          online: online,
                          errorMessage: auth.status == AuthStatus.failure ? auth.message : null,
                          onToggleObscure: () => setState(() => _obscure = !_obscure),
                          onSubmit: _submit,
                        )),
                      ],
                    )
                  : Column(
                      children: [
                        const _BrandPanel(compact: true),
                        const SizedBox(height: 24),
                        _LoginForm(
                          formKey: _formKey,
                          email: _email,
                          password: _password,
                          obscure: _obscure,
                          submitting: _submitting,
                          online: online,
                          errorMessage: auth.status == AuthStatus.failure ? auth.message : null,
                          onToggleObscure: () => setState(() => _obscure = !_obscure),
                          onSubmit: _submit,
                        ),
                      ],
                    ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        child: Text(
          '${AppStrings.institution}  •  v${AppStrings.appVersion}',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: scheme.onSurface.withOpacity(0.6)),
        ),
      ),
    );
  }
}

class _BrandPanel extends StatelessWidget {
  const _BrandPanel({this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 22 : 40),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          Icon(Icons.school, size: compact ? 36 : 56, color: scheme.onPrimary),
          SizedBox(height: compact ? 12 : 28),
          Text(AppStrings.appName,
              style: TextStyle(
                fontSize: compact ? 24 : 34,
                fontWeight: FontWeight.w800,
                color: scheme.onPrimary,
                letterSpacing: 1,
              )),
          const SizedBox(height: 8),
          Text(AppStrings.institution,
              style: TextStyle(color: scheme.onPrimary.withOpacity(0.88), fontSize: 15)),
          const SizedBox(height: 16),
          Text(AppStrings.mission,
              style: TextStyle(color: scheme.onPrimary.withOpacity(0.75), fontSize: 13)),
          if (!compact) ...[
            const Spacer(),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: const [
                Chip(label: Text('Principal'), avatar: Icon(Icons.admin_panel_settings_outlined, size: 16)),
                Chip(label: Text('HOD'), avatar: Icon(Icons.business_outlined, size: 16)),
                Chip(label: Text('Staff'), avatar: Icon(Icons.badge_outlined, size: 16)),
                Chip(label: Text('Student'), avatar: Icon(Icons.school_outlined, size: 16)),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _LoginForm extends StatelessWidget {
  const _LoginForm({
    required this.formKey,
    required this.email,
    required this.password,
    required this.obscure,
    required this.submitting,
    required this.online,
    required this.errorMessage,
    required this.onToggleObscure,
    required this.onSubmit,
  });

  final GlobalKey<FormState> formKey;
  final TextEditingController email;
  final TextEditingController password;
  final bool obscure;
  final bool submitting;
  final bool online;
  final String? errorMessage;
  final VoidCallback onToggleObscure;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Sign in', style: Theme.of(context).textTheme.headlineMedium),
              const SizedBox(height: 6),
              Text('Use your institutional credentials',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 24),
              if (!online)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text('Offline — sign in requires an internet connection.',
                        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
                  ),
                ),
              if (errorMessage != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(errorMessage!,
                        style: TextStyle(color: Theme.of(context).colorScheme.onErrorContainer)),
                  ),
                ),
              TextFormField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Institutional email',
                  prefixIcon: Icon(Icons.mail_outline),
                ),
                validator: InputValidators.email,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: password,
                obscureText: obscure,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => onSubmit(),
                decoration: InputDecoration(
                  labelText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline),
                  suffixIcon: IconButton(
                    tooltip: obscure ? 'Show password' : 'Hide password',
                    icon: Icon(obscure ? Icons.visibility_outlined : Icons.visibility_off_outlined),
                    onPressed: onToggleObscure,
                  ),
                ),
                validator: InputValidators.loginPassword,
              ),
              const SizedBox(height: 24),
              ElevatedButton(
                onPressed: submitting || !online ? null : onSubmit,
                child: submitting
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Sign in'),
              ),
              const SizedBox(height: 16),
              TextButton.icon(
                onPressed: () => context.go(RoutePaths.register),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                label: const Text('Register as HOD, Staff or Student'),
              ),
              const SizedBox(height: 8),
              Text(
                'New accounts require approval from your HOD or the Principal.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
