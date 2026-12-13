// lib/widgets/privacy_policy_dialog.dart
// In-app Privacy Policy summary and link for Staff users (login screen & drawer).

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_theme.dart';

const String kPrivacyPolicyUrl =
    'https://ibrahim-malik-05.github.io/School-Grading-App/privacy-policy.html';

Future<void> showPrivacyPolicyDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _PrivacyPolicyDialog(),
  );
}

class _PrivacyPolicyDialog extends StatelessWidget {
  const _PrivacyPolicyDialog();

  Future<void> _openFullPolicy(BuildContext context) async {
    final uri = Uri.parse(kPrivacyPolicyUrl);
    var launched = false;
    try {
      launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      launched = false;
    }

    if (!launched) {
      await Clipboard.setData(const ClipboardData(text: kPrivacyPolicyUrl));
      if (!context.mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text('Could not open browser. Privacy Policy URL copied to clipboard.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);
    return AlertDialog(
      key: const Key('privacyPolicyDialog'),
      scrollable: true,
      icon: Icon(Icons.privacy_tip_outlined, color: semantic.accent, size: 32),
      title: const Text('Privacy Policy'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'School Grading Staff is for authorized school Teachers, Class Teachers, '
              'and Vice Principals. Accounts are managed by your school Administrator.',
            ),
            const SizedBox(height: 12),
            const _PolicyPoint(
              title: 'School & Account Data',
              body: 'Login IDs, staff profiles, classes, students, marks, and reminders are sent '
                  'over HTTPS to the school grading API hosted on Microsoft Azure.',
            ),
            const _PolicyPoint(
              title: 'Push Notifications',
              body: 'Android push alerts use Firebase Cloud Messaging with generic alert text only '
                  '(no student names or reminder notes in push payloads). Device tokens are unregistered on logout.',
            ),
            const _PolicyPoint(
              title: 'Performance Reviews',
              body: 'Real student records never leave the school backend for external AI; optional Gemini '
                  'use is code-gated strictly to synthetic demo data without names or IDs.',
            ),
            const _PolicyPoint(
              title: 'On-Device Storage & Tracking',
              body: 'App code saves your appearance theme in SharedPreferences and keeps your active session '
                  'token in memory only; Firebase/Android manage local push state. No ads or analytics SDKs are used.',
            ),
            const _PolicyPoint(
              title: 'Requests & Contact',
              body: 'Contact your school Grading System Administrator for account or student-record requests, '
                  'or ibrahimmalik5605@gmail.com for developer privacy inquiries.',
            ),
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: semantic.surfaceSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: semantic.border),
              ),
              child: SelectableText(
                kPrivacyPolicyUrl,
                key: const Key('privacyPolicyUrlText'),
                style: TextStyle(fontSize: 12, color: semantic.muted),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          key: const Key('openPrivacyPolicyUrlButton'),
          onPressed: () => _openFullPolicy(context),
          icon: const Icon(Icons.open_in_new, size: 18),
          label: const Text('Open full policy'),
        ),
      ],
    );
  }
}

class _PolicyPoint extends StatelessWidget {
  final String title;
  final String body;
  const _PolicyPoint({required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(body),
        ],
      ),
    );
  }
}
