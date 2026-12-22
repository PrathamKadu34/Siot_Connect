import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/failures.dart';
import '../../core/network/api_client.dart';
import '../../core/responsive/breakpoints.dart';
import '../../data/models/campus_models.dart';
import '../../domain/entities/role.dart';
import '../../state/auth_controller.dart';
import '../../state/providers.dart';
import '../../state/sync_controller.dart';
import '../common/ui_states.dart';

/// Certificate registry, secure download metadata, verification and admin issuance.
class CertificatesScreen extends ConsumerStatefulWidget {
  const CertificatesScreen({super.key});
  @override
  ConsumerState<CertificatesScreen> createState() => _CertificatesScreenState();
}

class _CertificatesScreenState extends ConsumerState<CertificatesScreen> {
  ApiClient get _api => ref.read(apiClientProvider);

  final _verify = TextEditingController();
  final _studentUserId = TextEditingController();
  final _title = TextEditingController();
  final _authority = TextEditingController();
  final _issuedAt = TextEditingController();
  final _code = TextEditingController();
  final _documentName = TextEditingController();

  bool _loading = true, _busy = false;
  String? _error;
  List<CertificateModel> _items = const [];
  Map<String, dynamic>? _downloadInfo, _verification;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [
      _verify, _studentUserId, _title, _authority, _issuedAt, _code, _documentName
    ]) { c.dispose(); }
    super.dispose();
  }

  void _notify(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _load() async {
    setState(() { _loading = true; _error = null; });
    try {
      final response = await _api.get('/api/v1/certificates');
      final raw = response['items'] ?? response['certificates'] ?? response['value'];
      final items = raw is List
          ? raw.whereType<Map<String, dynamic>>()
              .map(CertificateModel.fromJson).toList()
          : <CertificateModel>[];
      if (!mounted) return;
      setState(() => _items = items);
      try { ref.read(syncControllerProvider.notifier).cacheRead('certificates', response); }
      catch (_) {}
    } on Failure catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not load certificates');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _requestDownload(CertificateModel cert) async {
    setState(() => _busy = true);
    try {
      final info = await _api.get('/api/v1/certificates/${cert.id}/download');
      if (!mounted) return;
      setState(() => _downloadInfo = info);
      final name = info['fileName'] ?? info['documentName'] ?? cert.documentName ?? cert.title;
      final code = info['verificationCode'] ?? cert.verificationCode;
      _notify('Access confirmed: $name · Verification code $code');
    } on Failure catch (e) { _notify(e.message); }
    catch (_) { _notify('Could not confirm download access'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _issue() async {
    final studentUserId = _studentUserId.text.trim(), title = _title.text.trim();
    final authority = _authority.text.trim(), code = _code.text.trim();
    final documentName = _documentName.text.trim();
    if (studentUserId.isEmpty || title.isEmpty || authority.isEmpty ||
        code.isEmpty || documentName.isEmpty) {
      _notify('Complete all required issuance fields');
      return;
    }
    final issuedAt = _issuedAt.text.trim().isEmpty
        ? DateTime.now().toIso8601String().substring(0, 10)
        : _issuedAt.text.trim();
    setState(() => _busy = true);
    try {
      await _api.post('/api/v1/certificates', <String, dynamic>{
        'studentUserId': studentUserId, 'title': title,
        'issuingAuthority': authority, 'issuedAt': issuedAt,
        'verificationCode': code, 'documentName': documentName,
      });
      for (final c in [_studentUserId, _title, _authority, _issuedAt, _code, _documentName]) {
        c.clear();
      }
      if (mounted) { _notify('Certificate issued on the server'); await _load(); }
    } on Failure catch (e) { _notify(e.message); }
    catch (_) { _notify('Could not issue certificate'); }
    finally { if (mounted) setState(() => _busy = false); }
  }

  Future<void> _verifyCode() async {
    final code = _verify.text.trim();
    if (code.isEmpty) { _notify('Enter a verification code'); return; }
    setState(() => _busy = true);
    try {
      final response = await _api
          .get('/api/v1/certificates/verify/${Uri.encodeComponent(code)}');
      final rawValid = response['valid'] ?? response['verified'];
      final status = response['status'] as String?;
      final valid = rawValid is bool ? rawValid
          : status != null ? status.toLowerCase() == 'valid'
          : response['certificate'] != null;
      final cert = response['certificate'] as Map<String, dynamic>? ?? response;
      if (mounted) setState(() => _verification = {
        'valid': valid, 'title': cert['title'],
        'issuingAuthority': cert['issuingAuthority'], 'issuedAt': cert['issuedAt'],
        'message': response['message'],
      });
    } on Failure catch (e) {
      if (mounted) setState(() => _verification = {'valid': false, 'message': e.message});
    } catch (_) {
      if (mounted) setState(() => _verification = {'valid': false, 'message': 'Verification unavailable'});
    } finally { if (mounted) setState(() => _busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(authControllerProvider).user?.role == AppRole.admin;
    return Padding(padding: EdgeInsets.all(context.pagePadding),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionHeader(title: 'Certificates',
            subtitle: 'Issued records, secure access metadata and public verification'),
        Expanded(child: RefreshIndicator(onRefresh: _load,
          child: ListView(physics: const AlwaysScrollableScrollPhysics(), children: [
            if (_loading) const SizedBox(height: 260,
                child: LoadingView(message: 'Loading certificates…'))
            else if (_error != null) SizedBox(height: 260,
                child: ErrorView(message: _error!, onRetry: _load))
            else ...[
              if (_items.isEmpty) const EmptyView(title: 'No certificates',
                  subtitle: 'No certificate records are available for your scope.',
                  icon: Icons.workspace_premium_outlined)
              else for (final cert in _items) _CertCard(cert, _busy, _requestDownload),
              if (_downloadInfo != null) _DownloadCard(_downloadInfo!),
              const SizedBox(height: 12),
              _VerifyCard(_verify, _verification, _busy, _verifyCode),
              if (isAdmin) ...[const SizedBox(height: 12), _IssueForm(
                controllers: [_studentUserId, _title, _authority, _issuedAt, _code, _documentName],
                busy: _busy, onIssue: _issue)],
            ],
          ])),
        ),
      ]));
  }
}

class _CertCard extends StatelessWidget {
  const _CertCard(this.cert, this.busy, this.onDownload);
  final CertificateModel cert;
  final bool busy;
  final void Function(CertificateModel) onDownload;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.workspace_premium_outlined, color: scheme.secondary),
          const SizedBox(width: 10),
          Expanded(child: Text(cert.title, style: Theme.of(context).textTheme.titleMedium)),
        ]),
        const SizedBox(height: 8),
        Text('Authority: ${cert.issuingAuthority}'),
        if (cert.studentName != null) Text('Student: ${cert.studentName}'),
        Text('Issued: ${cert.issuedAt}'),
        if (cert.documentName != null) Text('Document: ${cert.documentName}'),
        const SizedBox(height: 10),
        Container(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(color: scheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(8)),
          child: Text('Verification code: ${cert.verificationCode}',
              style: Theme.of(context).textTheme.labelLarge)),
        Align(alignment: Alignment.centerRight, child: TextButton.icon(
          onPressed: busy ? null : () => onDownload(cert),
          icon: const Icon(Icons.lock_open_outlined),
          label: const Text('Confirm download access'))),
      ])));
  }
}

class _DownloadCard extends StatelessWidget {
  const _DownloadCard(this.info);
  final Map<String, dynamic> info;
  @override
  Widget build(BuildContext context) => Card(child: ListTile(
    leading: const Icon(Icons.verified_user_outlined),
    title: const Text('Secure download metadata'),
    subtitle: Text([
      'File: ${info['fileName'] ?? info['documentName'] ?? 'Not specified'}',
      if (info['verificationCode'] != null) 'Code: ${info['verificationCode']}',
      if (info['expiresAt'] != null) 'Expires: ${info['expiresAt']}',
    ].join('\n'))));
}

class _VerifyCard extends StatelessWidget {
  const _VerifyCard(this.controller, this.result, this.busy, this.onVerify);
  final TextEditingController controller;
  final Map<String, dynamic>? result;
  final bool busy;
  final VoidCallback onVerify;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Public verification', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: controller,
              decoration: const InputDecoration(labelText: 'Verification code', isDense: true))),
          const SizedBox(width: 10),
          FilledButton(onPressed: busy ? null : onVerify, child: const Text('Verify')),
        ]),
        if (result != null) ...[
          const SizedBox(height: 12),
          Row(children: [
            Icon(result!['valid'] == true ? Icons.check_circle_outline : Icons.cancel_outlined,
                color: result!['valid'] == true ? scheme.primary : scheme.error),
            const SizedBox(width: 8),
            Text(result!['valid'] == true ? 'Valid certificate' : 'Invalid certificate'),
          ]),
          for (final key in ['title', 'issuingAuthority', 'issuedAt', 'message'])
            if (result![key] != null) Padding(padding: const EdgeInsets.only(top: 4),
              child: Text('${result![key]}', style: Theme.of(context).textTheme.bodySmall)),
        ],
      ])));
  }
}

class _IssueForm extends StatelessWidget {
  const _IssueForm({required this.controllers, required this.busy, required this.onIssue});
  /// Order: studentUserId, title, issuingAuthority, issuedAt, code, documentName.
  final List<TextEditingController> controllers;
  final bool busy;
  final VoidCallback onIssue;

  @override
  Widget build(BuildContext context) {
    const labels = ['Student user ID', 'Title', 'Issuing authority',
      'Issued at (YYYY-MM-DD, optional)', 'Verification code', 'Document name'];
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Issue certificate (admin)', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 10),
        for (var i = 0; i < labels.length; i++)
          Padding(padding: const EdgeInsets.only(bottom: 10),
            child: TextField(controller: controllers[i],
              decoration: InputDecoration(labelText: labels[i], isDense: true))),
        Align(alignment: Alignment.centerRight, child: FilledButton.icon(
          onPressed: busy ? null : onIssue,
          icon: const Icon(Icons.add_task), label: const Text('Issue certificate'))),
      ])));
  }
}
