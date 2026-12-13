// lib/screens/auth/change_password_screen.dart
// Two modes:
//  forced = true  -> first login / after Admin reset. No back button,
//                    user MUST set a new password before using the app.
//  forced = false -> opened from the side menu, can go back.

import 'package:material_ui/material_ui.dart';

import '../../app_portal.dart';
import '../../services/current_service.dart';
import '../../services/notification_center.dart';
import '../../services/push_service.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';

class ChangePasswordScreen extends StatefulWidget {
  final bool forced;
  const ChangePasswordScreen({super.key, required this.forced});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _currentController = TextEditingController();
  final _newController = TextEditingController();
  final _confirmController = TextEditingController();
  bool _isSaving = false;
  bool _hideCurrent = true;
  bool _hideNew = true;
  bool _hideConfirm = true;

  @override
  void dispose() {
    _currentController.dispose();
    _newController.dispose();
    _confirmController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    try {
      await dataService.changePassword(
          _currentController.text, _newController.text);
      if (!mounted) return;
      showMessage(context, 'Password changed successfully.');
      if (widget.forced) {
        // Now they may enter the app
        goToPortalHome(context, dataService.currentUser!);
      } else {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  Future<void> _logout() async {
    await pushService.unregisterBeforeLogout();
    notificationCenter.stop();
    dataService.logout();
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.clearSnackBars();
      goToPortalLogin(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = dataService.currentUser;
    final semantic = AppSemanticColors.of(context);
    final appBarForeground =
        Theme.of(context).appBarTheme.foregroundColor ?? Colors.white;

    return PopScope(
      canPop: !widget.forced, // block the Android back button when forced
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Change Password'),
          automaticallyImplyLeading: !widget.forced,
          actions: [
            if (widget.forced)
              TextButton(
                onPressed: _logout,
                child: Text('Logout', style: TextStyle(color: appBarForeground)),
              ),
          ],
        ),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.forced)
                      Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: semantic.warningSurface,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: semantic.warning.withValues(alpha: 0.45),
                          ),
                        ),
                        child: Text(
                          'Welcome ${user?.fullName ?? ''}!\n\n'
                          'You are using a temporary password. '
                          'Set a new password to continue.',
                        ),
                      ),
                    if (user != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Text(
                          'Login ID: ${user.loginId}',
                          style: TextStyle(color: semantic.muted),
                        ),
                      ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _currentController,
                      obscureText: _hideCurrent,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: widget.forced
                            ? 'Temporary password'
                            : 'Current password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_hideCurrent ? Icons.visibility : Icons.visibility_off),
                          tooltip: _hideCurrent ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => _hideCurrent = !_hideCurrent),
                        ),
                      ),
                      validator: (v) =>
                          (v == null || v.isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _newController,
                      obscureText: _hideNew,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'New password',
                        prefixIcon: const Icon(Icons.lock),
                        helperText: 'At least 8 characters, with a letter and a number',
                        suffixIcon: IconButton(
                          icon: Icon(_hideNew ? Icons.visibility : Icons.visibility_off),
                          tooltip: _hideNew ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => _hideNew = !_hideNew),
                        ),
                      ),
                      validator: (v) {
                        if (v == null || v.length < 8) {
                          return 'At least 8 characters';
                        }
                        return null; // other rules are checked by the server
                      },
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _confirmController,
                      obscureText: _hideConfirm,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _save(),
                      decoration: InputDecoration(
                        labelText: 'Confirm new password',
                        prefixIcon: const Icon(Icons.lock),
                        suffixIcon: IconButton(
                          icon: Icon(_hideConfirm ? Icons.visibility : Icons.visibility_off),
                          tooltip: _hideConfirm ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => _hideConfirm = !_hideConfirm),
                        ),
                      ),
                      validator: (v) => v != _newController.text
                          ? 'Passwords do not match'
                          : null,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _isSaving ? null : _save,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                      ),
                      child: _isSaving
                          ? const SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Save new password'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
