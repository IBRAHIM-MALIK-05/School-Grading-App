// lib/screens/auth/portal_login_form.dart
// Shared single-portal login form used by StaffLoginScreen (main.dart) and
// AdminLoginScreen (main_admin.dart). Contains NO switcher between portals.

import 'package:material_ui/material_ui.dart';

import '../../app_portal.dart';
import '../../services/current_service.dart';
import '../../services/theme_controller.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/privacy_policy_dialog.dart';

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
  final Widget? headerWidget;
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
    this.headerWidget,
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
      setState(() => _errorMessage = 'Please enter your Login ID and password.');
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
      barrierDismissible: true,
      builder: (_) => _ForgotPasswordDialog(
        initialLoginId: _loginIdController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final semantic = AppSemanticColors.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final accent = semantic.resolveStatus(widget.accentColor);
    final buttonBg = isDark && widget.portal == AppPortal.staff
        ? theme.colorScheme.primary
        : widget.accentColor;
    final buttonFg = isDark && widget.portal == AppPortal.staff
        ? theme.colorScheme.onPrimary
        : Colors.white;

    final formBody = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.headerWidget ?? Icon(widget.headerIcon, size: 84, color: accent),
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
            style: TextStyle(color: semantic.muted),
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
        if (_errorMessage.isNotEmpty) _errorBox(semantic),
        ElevatedButton.icon(
          key: const Key('loginSubmitButton'),
          onPressed: _isLoading ? null : _handleLogin,
          style: ElevatedButton.styleFrom(
            backgroundColor: buttonBg,
            foregroundColor: buttonFg,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            padding: const EdgeInsets.symmetric(vertical: 16),
          ),
          icon: _isLoading
              ? SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2, color: buttonFg),
                )
              : Icon(widget.buttonIcon),
          label: Text(widget.buttonLabel, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        if (widget.portal == AppPortal.staff) ...[
          const SizedBox(height: 12),
          Center(
            child: TextButton.icon(
              key: const Key('loginPrivacyPolicyButton'),
              onPressed: () => showPrivacyPolicyDialog(context),
              icon: Icon(Icons.privacy_tip_outlined, size: 18, color: semantic.muted),
              label: Text('Privacy Policy', style: TextStyle(color: semantic.muted)),
            ),
          ),
        ],
      ],
    );

    final useCard = widget.desktopCard && MediaQuery.sizeOf(context).width >= 600;

    return Scaffold(
      backgroundColor: useCard ? theme.scaffoldBackgroundColor : semantic.surfaceCard,
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24.0),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: useCard ? 460 : 420),
                  child: useCard
                      ? Card(
                          elevation: 2,
                          color: semantic.surfaceCard,
                          child: Padding(
                            padding: const EdgeInsets.all(32.0),
                            child: formBody,
                          ),
                        )
                      : formBody,
                ),
              ),
            ),
            if (widget.portal == AppPortal.staff)
              Positioned(
                top: 8,
                right: 8,
                child: _LoginThemeMenu(semantic: semantic),
              ),
          ],
        ),
      ),
    );
  }

  Widget _portalBadge(Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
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

  Widget _errorBox(AppSemanticColors semantic) {
    return Container(
      key: const Key('loginErrorBox'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: semantic.dangerSurface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: semantic.danger.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, color: semantic.danger, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _errorMessage,
              style: TextStyle(color: semantic.danger, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoginThemeMenu extends StatelessWidget {
  final AppSemanticColors semantic;
  const _LoginThemeMenu({required this.semantic});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeController,
      builder: (context, currentMode, _) {
        final icon = switch (currentMode) {
          ThemeMode.light => Icons.light_mode_outlined,
          ThemeMode.dark => Icons.dark_mode_outlined,
          ThemeMode.system => Icons.brightness_auto_outlined,
        };
        return PopupMenuButton<ThemeMode>(
          key: const Key('loginThemeButton'),
          tooltip: 'Appearance',
          initialValue: currentMode,
          icon: Icon(icon, color: semantic.muted),
          onSelected: themeController.setMode,
          itemBuilder: (context) => [
            for (final item in const [
              (ThemeMode.system, 'System', Icons.brightness_auto_outlined),
              (ThemeMode.light, 'Light', Icons.light_mode_outlined),
              (ThemeMode.dark, 'Dark', Icons.dark_mode_outlined),
            ])
              PopupMenuItem<ThemeMode>(
                value: item.$1,
                child: Row(
                  children: [
                    Icon(item.$3, size: 18),
                    const SizedBox(width: 10),
                    Expanded(child: Text(item.$2)),
                    if (currentMode == item.$1) Icon(Icons.check, size: 18, color: semantic.accent),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ForgotPasswordDialog extends StatefulWidget {
  final String initialLoginId;
  const _ForgotPasswordDialog({required this.initialLoginId});

  @override
  State<_ForgotPasswordDialog> createState() => _ForgotPasswordDialogState();
}

class _ForgotPasswordDialogState extends State<_ForgotPasswordDialog> {
  late final TextEditingController _loginIdController;
  bool _submitting = false;
  String? _error;
  String? _confirmation;

  @override
  void initState() {
    super.initState();
    _loginIdController = TextEditingController(text: widget.initialLoginId);
  }

  @override
  void dispose() {
    _loginIdController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final loginId = _loginIdController.text.trim();
    if (loginId.isEmpty) {
      setState(() => _error = 'Please enter your Login ID.');
      return;
    }
    if (loginId.length > 100) {
      setState(() => _error = 'Login ID is too long.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      final message = await dataService.requestPasswordReset(loginId);
      if (!mounted) return;
      setState(() => _confirmation = message);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final semantic = AppSemanticColors.of(context);

    if (_confirmation != null) {
      return AlertDialog(
        scrollable: true,
        icon: Icon(Icons.check_circle_outline, color: semantic.success, size: 40),
        title: const Text('Request submitted'),
        content: Text(
          _confirmation!,
          key: const Key('forgotPasswordConfirmation'),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Done'),
          ),
        ],
      );
    }

    return AlertDialog(
      scrollable: true,
      icon: Icon(Icons.lock_reset, size: 36, color: semantic.accent),
      title: const Text('Reset password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Enter your Login ID to send a reset request to the school Admin. '
            'After verifying your identity, they will share a temporary password '
            'through a trusted school channel.',
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('forgotPasswordLoginId'),
            controller: _loginIdController,
            enabled: !_submitting,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submitting ? null : _submit(),
            decoration: const InputDecoration(
              labelText: 'Login ID',
              hintText: 'e.g. ahmad.khan',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              key: const Key('forgotPasswordError'),
              style: TextStyle(color: semantic.danger, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitting ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('forgotPasswordSubmit'),
          onPressed: _submitting ? null : _submit,
          child: _submitting
              ? const SizedBox(
                  height: 18,
                  width: 18,
                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                )
              : const Text('Send request'),
        ),
      ],
    );
  }
}
