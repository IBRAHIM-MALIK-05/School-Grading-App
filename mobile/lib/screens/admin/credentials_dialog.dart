// lib/screens/admin/credentials_dialog.dart
// Shown to the Admin right after "Create Account" or "Reset Password".
// The temporary password is shown ONLY here, once, for the Admin to share
// in person, via a copied message, or by pasting into an email draft.
// Security: never place the temporary password in a URL, log, or database field.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../models/account.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';

typedef CredentialsUrlLauncher = Future<bool> Function(Uri uri);

@visibleForTesting
CredentialsUrlLauncher? credentialsEmailLauncherOverride;

/// Builds a mailto: draft URI using the saved email address without including
/// the temporary password anywhere in the URL.
Uri buildCredentialsEmailDraftUri(Credentials credentials, {required bool isReset}) {
  final to = credentials.contactEmail?.trim() ?? '';
  final subject = isReset
      ? 'School Grading App password reset'
      : 'Your School Grading App account';
  final actionLine = isReset
      ? 'Your password has been reset by the school Admin.'
      : 'Your account for the School Grading App has been created.';
  final body = 'Hello ${credentials.fullName},\n\n'
      '$actionLine\n\n'
      'Login ID: ${credentials.loginId}\n'
      'Temporary password: [paste from the Admin credentials dialog]\n\n'
      'You will be asked to set your own password when you log in.\n'
      'Your Login ID cannot be changed.\n\n'
      'Regards,\nSchool Admin';

  return Uri(
    scheme: 'mailto',
    path: to,
    query: 'subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}',
  );
}

Future<void> showCredentialsDialog(
  BuildContext context,
  Credentials credentials, {
  required bool isReset,
}) {
  return showDialog(
    context: context,
    barrierDismissible: false, // must press Done
    builder: (_) => _CredentialsDialog(credentials: credentials, isReset: isReset),
  );
}

class _CredentialsDialog extends StatelessWidget {
  final Credentials credentials;
  final bool isReset;
  const _CredentialsDialog({required this.credentials, required this.isReset});

  String? get _savedEmail {
    final trimmed = credentials.contactEmail?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  String get _messageText =>
      'Hello ${credentials.fullName},\n\n'
      '${isReset ? 'Your password has been reset by the school Admin.' : 'Your account for the School Grading App has been created.'}\n\n'
      'Login ID: ${credentials.loginId}\n'
      'Temporary password: ${credentials.temporaryPassword}\n\n'
      'You will be asked to set your own password when you log in.\n'
      'Your Login ID cannot be changed.\n\n'
      'Regards,\nSchool Admin';

  Future<void> _copyAll(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: _messageText));
    if (context.mounted) showMessage(context, 'Copied to clipboard.');
  }

  Future<void> _copyPasswordOnly(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: credentials.temporaryPassword));
    if (context.mounted) {
      showMessage(context, 'Temporary password copied to clipboard.');
    }
  }

  Future<void> _openEmailDraft(BuildContext context) async {
    if (_savedEmail == null) return;
    final uri = buildCredentialsEmailDraftUri(credentials, isReset: isReset);
    var opened = false;
    try {
      final launcher = credentialsEmailLauncherOverride ??
          (u) => launchUrl(u, mode: LaunchMode.externalApplication);
      opened = await launcher(uri);
    } catch (_) {
      opened = false;
    }
    if (!context.mounted) return;
    if (opened) {
      showMessage(
        context,
        'Email draft opened. Paste the temporary password from this dialog before sending.',
      );
    } else {
      showMessage(
        context,
        'Could not open an email draft. Use Copy to share the details through a trusted school channel.',
        isError: true,
      );
    }
  }

  // Label on top, value below (long emails don't break in the middle)
  Widget _row(String label, String value, {Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          Row(
            children: [
              Expanded(
                child: SelectableText(
                  value,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                ),
              ),
              ?trailing,
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final savedEmail = _savedEmail;
    final semantic = AppSemanticColors.of(context);

    return AlertDialog(
      scrollable: true, // fits small phone screens
      icon: Icon(Icons.verified_user, color: semantic.success, size: 40),
      title: Text(isReset ? 'Password reset' : 'Account created'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _row('Name', credentials.fullName),
          _row('Login ID', credentials.loginId),
          _row(
            'Temporary password',
            credentials.temporaryPassword,
            trailing: IconButton(
              key: const Key('copyPasswordOnlyButton'),
              tooltip: 'Copy temporary password',
              icon: const Icon(Icons.copy, size: 18),
              onPressed: () => _copyPasswordOnly(context),
            ),
          ),
          if (savedEmail != null)
            _row('Contact email', savedEmail)
          else ...[
            const SizedBox(height: 8),
            Container(
              key: const Key('noEmailNotice'),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: semantic.infoSurface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: semantic.accent.withValues(alpha: 0.35)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: semantic.accent),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'No email address is saved for this account. Deliver this temporary '
                      'password to the verified staff member in person or through another '
                      'trusted school channel.',
                      style: TextStyle(fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: semantic.warningSurface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: semantic.warning.withValues(alpha: 0.35)),
            ),
            child: Text(
              savedEmail != null
                  ? 'This temporary password is shown only once and is not sent automatically. '
                      'Paste it into your email draft or share it with the verified staff member '
                      'through a trusted school channel.\n'
                      'The user must change it at first login.'
                  : 'This temporary password is shown only once and is not sent automatically. '
                      'Give it to the verified staff member in person or through a trusted school channel.\n'
                      'The user must change it at first login.',
              style: const TextStyle(fontSize: 13),
            ),
          ),
        ],
      ),
      actions: [
        OutlinedButton.icon(
          key: const Key('copyCredentialsButton'),
          onPressed: () => _copyAll(context),
          icon: const Icon(Icons.copy),
          label: const Text('Copy'),
        ),
        if (savedEmail != null)
          OutlinedButton.icon(
            key: const Key('openEmailDraftButton'),
            onPressed: () => _openEmailDraft(context),
            icon: const Icon(Icons.mail_outline),
            label: const Text('Open email draft'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
