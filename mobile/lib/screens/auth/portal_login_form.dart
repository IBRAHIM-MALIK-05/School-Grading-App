// lib/screens/auth/portal_login_form.dart
// Shared single-portal login form used by StaffLoginScreen (main.dart) and
// AdminLoginScreen (main_admin.dart). Contains NO switcher between portals.

import 'package:flutter/material.dart';

import '../../app_portal.dart';
import '../../services/current_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';

class PortalLoginForm extends StatefulWidget {
  final AppPortal portal;
  final IconData headerIcon;
  final IconData badgeIcon;
  final String badgeText;
  final Color accentColor;
  final String idLabel;
  final String idHint;
  final String buttonLabel;
  final IconData buttonIcon;
  final String? subtitle;
  final bool desktopCard;
  final bool showForgotPassword;
  final bool autofocusId;
  final String? initialError;

  const PortalLoginForm({
    super.key,
    required this.portal,
    required this.headerIcon,
    required this.badgeIcon,
    required this.badgeText,
    required this.accentColor,
    required this.idLabel,
    required this.idHint,
    required this.buttonLabel,
    required this.buttonIcon,
    this.subtitle,
    this.desktopCard = false,
    this.showForgotPassword = true,
    this.autofocusId = false,
    this.initialError,
  });

  @override
  State<PortalLoginForm> createState() => _PortalLoginFormState();
}

class _PortalLoginFormState extends State<PortalLoginForm> {
  final _loginIdController = TextEditingController();
  final _passwordController = TextEditingController();
  late String _errorMessage = widget.initialError ?? '';
  bool _isLoading = false;
  bool _hidePassword = true;

  @override
  void dispose() {
    _loginIdController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _handleLogin() async {
    final loginId = _loginIdController.text.trim();
    final password = _passwordController.text;

    if (loginId.isEmpty || password.isEmpty) {
      setState(() => _errorMessage = 'Please fill in all fields.');
      return;
    }

    setState(() {
      _errorMessage = '';
      _isLoading = true;
    });

    try {
      final portalName = widget.portal == AppPortal.admin ? 'admin' : 'staff';
      final user = await dataService.login(loginId, password, portal: portalName);
      if (!mounted) return;

      // Client defense-in-depth alongside server-side portal enforcement
      if (widget.portal == AppPortal.staff && user.isAdmin) {
        dataService.logout();
        setState(() => _errorMessage = 'This is an Admin account. Please use the Admin Dashboard.');
        return;
      }
      if (widget.portal == AppPortal.admin && !user.isAdmin) {
        dataService.logout();
        setState(() => _errorMessage = 'This dashboard is for Admins only. Please use the Staff app.');
        return;
      }

      goToPortalHome(context, user);
    } catch (e) {
      if (mounted) setState(() => _errorMessage = errorText(e));
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showForgotPassword() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.support_agent, size: 40),
        title: const Text('Forgot your password?'),
        content: const Text(
          'Passwords can only be reset by the school Admin.\n\n'
          'Please contact the Admin. They will reset it and send you a '
          'temporary password on Gmail. You will then set a new password '
          'the first time you log in.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final accent = widget.accentColor;

    final formBody = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Icon(widget.headerIcon, size: 84, color: accent),
        const SizedBox(height: 16),
        const Text(
          'School Grading System',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
        ),
        if (widget.subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            widget.subtitle!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.muted),
          ),
        ],
        const SizedBox(height: 12),
        Center(child: _portalBadge(accent)),
        const SizedBox(height: 28),
        TextField(
          key: const Key('loginIdField'),
          controller: _loginIdController,
          autofocus: widget.autofocusId,
          keyboardType: TextInputType.emailAddress,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: widget.idLabel,
            hintText: widget.idHint,
            prefixIcon: const Icon(Icons.badge_outlined),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('passwordField'),
          controller: _passwordController,
          obscureText: _hidePassword,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _handleLogin(),
          decoration: InputDecoration(
            labelText: 'Password',
            prefixIcon: const Icon(Icons.lock),
            suffixIcon: IconButton(
              icon: Icon(_hidePassword ? Icons.visibility : Icons.visibility_off),
              tooltip: _hidePassword ? 'Show password' : 'Hide password',
              onPressed: () => setState(() => _hidePassword = !_hidePassword),
            ),
          ),
        ),
        if (widget.showForgotPassword)
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _showForgotPassword,
              child: const Text('Forgot password?'),
            ),
          )
        else
          const SizedBox(height: 20),
        if (_errorMessage.isNotEmpty) _errorBox(),
        ElevatedButton.icon(
          key: const Key('loginSubmitButton'),
          onPressed: _isLoading ? null : _handleLogin,
          style: ElevatedButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          icon: _isLoading
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : Icon(widget.buttonIcon),
          label: Text(widget.buttonLabel, style: const TextStyle(fontSize: 16)),
        ),
      ],
    );

    final useCard = widget.desktopCard && MediaQuery.sizeOf(context).width >= 600;

    return Scaffold(
      backgroundColor: useCard ? AppColors.background : Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24.0),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: useCard ? 460 : 420),
              child: useCard
                  ? Card(
                      elevation: 3,
                      color: Colors.white,
                      child: Padding(
                        padding: const EdgeInsets.all(32.0),
                        child: formBody,
                      ),
                    )
                  : formBody,
            ),
          ),
        ),
      ),
    );
  }

  Widget _portalBadge(Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(widget.badgeIcon, size: 18, color: accent),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              widget.badgeText,
              style: TextStyle(color: accent, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorBox() {
    return Container(
      key: const Key('loginErrorBox'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.danger.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline, color: AppColors.danger, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage,
              style: const TextStyle(color: AppColors.danger, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }
}
