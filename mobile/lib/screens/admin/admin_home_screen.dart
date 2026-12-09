// lib/screens/admin/admin_home_screen.dart
// Admin Panel: three tabs, each with its own search bar and "add" button.
//   Users    - accounts: search, Create account, Edit, Reset password
//   Classes  - classes: search, New class, Edit (name, Class Teacher, subjects + teachers)
//   Subjects - subjects: search, Add subject, Edit (rename / max marks), Delete if unused

import 'package:flutter/material.dart';

import '../../app_portal.dart';
import '../../models/account.dart';
import '../../models/app_notification.dart';
import '../../models/app_user.dart';
import '../../services/current_service.dart';
import '../../services/notification_center.dart';
import '../../widgets/app_drawer.dart';
import '../../widgets/app_theme.dart';
import '../../widgets/async_views.dart';
import '../../widgets/search_picker.dart';
import '../auth/change_password_screen.dart';
import '../shared/manage_students_screen.dart';
import 'create_account_screen.dart';
import 'credentials_dialog.dart';
import 'manage_classes_screen.dart';
import 'manage_subjects_screen.dart';

class AdminHomeScreen extends StatefulWidget {
  const AdminHomeScreen({super.key});

  @override
  State<AdminHomeScreen> createState() => _AdminHomeScreenState();
}

class _AdminHomeScreenState extends State<AdminHomeScreen> {
  int _selectedIndex = 0;
  final Set<int> _visited = {0};

  static const _sections = [
    (key: Key('adminNavUsers'), icon: Icons.people_alt_outlined, label: 'Users'),
    (key: Key('adminNavClasses'), icon: Icons.class_outlined, label: 'Classes'),
    (key: Key('adminNavSubjects'), icon: Icons.menu_book_outlined, label: 'Subjects'),
    (key: Key('adminNavStudents'), icon: Icons.manage_accounts_outlined, label: 'Manage Students'),
  ];

  void _selectSection(int index) {
    setState(() {
      _selectedIndex = index;
      _visited.add(index);
    });
  }

  void _logout() {
    notificationCenter.stop();
    dataService.logout();
    goToPortalLogin(context);
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width >= 900) {
      return _desktopLayout(context);
    }
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin Panel'),
          bottom: const TabBar(
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            indicatorColor: Colors.white,
            tabs: [
              Tab(icon: Icon(Icons.people_alt_outlined), text: 'Users'),
              Tab(icon: Icon(Icons.class_outlined), text: 'Classes'),
              Tab(icon: Icon(Icons.menu_book_outlined), text: 'Subjects'),
            ],
          ),
        ),
        drawer: const AppDrawer(adminHomeTitle: 'Admin Panel'),
        body: const TabBarView(
          children: [UsersTab(), ClassesTab(), SubjectsTab()],
        ),
      ),
    );
  }

  Widget _desktopLayout(BuildContext context) {
    final user = dataService.currentUser;
    final sectionTitle = _sections[_selectedIndex].label;
    final semantic = AppSemanticColors.of(context);

    return Scaffold(
      body: Row(
        children: [
          Container(
            width: 244,
            decoration: BoxDecoration(
              border: Border(right: BorderSide(color: semantic.border)),
            ),
            child: Material(
              color: semantic.surfaceCard,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                Container(
                  color: AppColors.primary,
                  padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Image.asset(
                            'assets/icon/admin/school_grading_admin_192.png',
                            key: const Key('adminSidebarLogo'),
                            width: 34,
                            height: 34,
                            fit: BoxFit.contain,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'School Grading',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppColors.danger,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Text(
                          'Admin Dashboard',
                          style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      ),
                      if (user != null) ...[
                        const SizedBox(height: 12),
                        Text(user.fullName,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
                        Text(user.loginId,
                            style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    children: [
                      for (int i = 0; i < _sections.length; i++)
                        ListTile(
                          key: _sections[i].key,
                          leading: Icon(
                            _sections[i].icon,
                            color: _selectedIndex == i ? AppColors.primary : null,
                          ),
                          title: Text(
                            _sections[i].label,
                            style: TextStyle(
                              fontWeight: _selectedIndex == i ? FontWeight.bold : FontWeight.normal,
                              color: _selectedIndex == i ? AppColors.primary : null,
                            ),
                          ),
                          selected: _selectedIndex == i,
                          selectedTileColor: AppColors.primary.withValues(alpha: 0.08),
                          onTap: () => _selectSection(i),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  key: const Key('adminChangePassword'),
                  leading: const Icon(Icons.password),
                  title: const Text('Change Password'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const ChangePasswordScreen(forced: false)),
                  ),
                ),
                ListTile(
                  key: const Key('adminLogout'),
                  leading: const Icon(Icons.logout, color: AppColors.danger),
                  title: const Text('Logout', style: TextStyle(color: AppColors.danger)),
                  onTap: _logout,
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        ),
          Expanded(
            child: Column(
              children: [
                AppBar(
                  automaticallyImplyLeading: false,
                  title: Text('Admin Panel — $sectionTitle'),
                ),
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 1000),
                      child: IndexedStack(
                        index: _selectedIndex,
                        children: [
                          _visited.contains(0)
                              ? const ScaffoldMessenger(child: UsersTab())
                              : const SizedBox.shrink(),
                          _visited.contains(1)
                              ? const ScaffoldMessenger(child: ClassesTab())
                              : const SizedBox.shrink(),
                          _visited.contains(2)
                              ? const ScaffoldMessenger(child: SubjectsTab())
                              : const SizedBox.shrink(),
                          _visited.contains(3)
                              ? const ScaffoldMessenger(child: ManageStudentsScreen(embedded: true))
                              : const SizedBox.shrink(),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- Users tab
class UsersTab extends StatefulWidget {
  const UsersTab({super.key});

  @override
  State<UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<UsersTab> with AutomaticKeepAliveClientMixin {
  late Future<List<AppUser>> _usersFuture;
  late Future<List<PasswordResetRequestItem>> _requestsFuture;
  final Set<int> _busyRequestIds = <int>{};
  String _query = '';
  String _roleFilter = 'all'; // all / teacher / vp

  // Small icon buttons, so Edit + Reset + Delete leave room for the login ID on a phone
  static const _tight = VisualDensity(horizontal: -4, vertical: -2);

  @override
  bool get wantKeepAlive => true; // keep the search when switching tabs

  @override
  void initState() {
    super.initState();
    _usersFuture = dataService.getUsers();
    _requestsFuture = dataService.getPasswordResetRequests();
  }

  Future<void> _reload() async {
    setState(() {
      _usersFuture = dataService.getUsers();
      _requestsFuture = dataService.getPasswordResetRequests();
    });
    try {
      await Future.wait([_usersFuture, _requestsFuture]);
    } catch (_) {} // FutureBuilder shows the error + Retry; do not rethrow into the caller
  }

  Future<void> _reloadRequests() async {
    setState(() {
      _requestsFuture = dataService.getPasswordResetRequests();
    });
    try {
      await _requestsFuture;
    } catch (_) {}
  }

  Future<void> _openForm({AppUser? existing}) async {
    await Navigator.push(context,
        MaterialPageRoute(builder: (_) => CreateAccountScreen(existing: existing)));
    _reload(); // show the new / edited user
  }

  Future<void> _resetPassword(AppUser user) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _VerifyIdentityResetDialog(
        fullName: user.fullName,
        loginId: user.loginId,
      ),
    );
    if (ok != true || !mounted) return;

    try {
      final credentials = await dataService.resetPassword(user.id, verifiedIdentity: true);
      if (!mounted) return;
      await showCredentialsDialog(context, credentials, isReset: true);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    }
  }

  Future<void> _resolveResetRequest(PasswordResetRequestItem req) async {
    if (_busyRequestIds.contains(req.id)) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => _VerifyIdentityResetDialog(
        fullName: req.fullName,
        loginId: req.loginId,
        requestedAt: req.requestedAt,
      ),
    );
    if (ok != true || !mounted) return;

    setState(() => _busyRequestIds.add(req.id));
    try {
      final credentials = await dataService.resolvePasswordResetRequest(
        req.id,
        verifiedIdentity: true,
      );
      if (!mounted) return;
      await showCredentialsDialog(context, credentials, isReset: true);
      if (mounted) _reload();
    } catch (e) {
      if (mounted) {
        showMessage(context, errorText(e), isError: true);
        _reload();
      }
    } finally {
      if (mounted) setState(() => _busyRequestIds.remove(req.id));
    }
  }

  Future<void> _rejectResetRequest(PasswordResetRequestItem req) async {
    if (_busyRequestIds.contains(req.id)) return;
    final ok = await confirmDialog(
      context,
      title: 'Reject reset request?',
      message: 'Reject password reset request for ${req.fullName} (${req.loginId})?\n\n'
          'Their current password will keep working.',
      confirmText: 'Reject',
      isDanger: true,
    );
    if (!ok || !mounted) return;

    setState(() => _busyRequestIds.add(req.id));
    try {
      await dataService.rejectPasswordResetRequest(req.id);
      if (!mounted) return;
      showMessage(context, 'Password reset request rejected.');
      _reload();
    } catch (e) {
      if (mounted) {
        showMessage(context, errorText(e), isError: true);
        _reload();
      }
    } finally {
      if (mounted) setState(() => _busyRequestIds.remove(req.id));
    }
  }

  // Soft delete: the account is hidden and cannot log in, but stays in the database.
  Future<void> _delete(AppUser user) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete ${user.fullName}?',
      message: '${user.fullName} (${user.loginId}) will be removed from the app and can no '
          'longer log in. Marks they entered are kept.\n\n'
          'A teacher who still leads a class or teaches subjects must hand them over first.',
      confirmText: 'Delete',
      isDanger: true,
    );
    if (!ok || !mounted) return;

    try {
      final message = await dataService.softDeleteUser(user.id);
      if (!mounted) return;
      showMessage(context, message);
      _reload();
    } catch (e) {
      if (mounted) showMessage(context, errorText(e), isError: true);
    }
  }

  bool _matches(AppUser u) {
    if (_roleFilter != 'all' && u.role != _roleFilter) return false;
    final q = _query.trim().toLowerCase();
    return q.isEmpty ||
        u.fullName.toLowerCase().contains(q) ||
        u.loginId.toLowerCase().contains(q) ||
        u.roleLabel.toLowerCase().contains(q) ||
        (u.classTeacherOfClassName?.toLowerCase().contains(q) ?? false);
  }

  Color _roleColor(String role) {
    if (role == 'admin') return AppColors.danger;
    if (role == 'vp') return AppColors.success;
    return AppColors.primary;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final me = dataService.currentUser!;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'users',
        onPressed: () => _openForm(),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Create account'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SearchBox(
                hint: 'Search users by name, login ID or class',
                onChanged: (v) => setState(() => _query = v)),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final f in const [('all', 'All'), ('teacher', 'Teachers'), ('vp', 'Principal / VP')])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f.$2),
                      selected: _roleFilter == f.$1,
                      onSelected: (_) => setState(() => _roleFilter = f.$1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: FutureBuilder<List<AppUser>>(
              future: _usersFuture,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LoadingView(message: 'Loading users...');
                }
                if (snapshot.hasError) {
                  return ErrorView(error: snapshot.error!, onRetry: _reload);
                }
                final all = snapshot.data!;
                final users = all.where(_matches).toList();

                return RefreshIndicator(
                  onRefresh: _reload,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    children: [
                      _resetRequestsPanel(),
                      const SizedBox(height: 12),
                      Text(
                        'Showing ${users.length} of ${all.length} accounts',
                        style: TextStyle(color: AppSemanticColors.of(context).muted),
                      ),
                      const SizedBox(height: 8),
                      if (users.isEmpty) const EmptyView(message: 'No user matches your search.'),
                      for (final user in users) _userCard(user, me),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _userCard(AppUser user, AppUser me) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: _roleColor(user.role).withValues(alpha: 0.12),
          foregroundColor: _roleColor(user.role),
          child: Text(user.fullName[0]),
        ),
        title: Text(user.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(user.loginId),
            Text(user.isClassTeacher
                // non-breaking spaces keep "Class 8 - B" together on one line
                ? 'Class Teacher • ${user.classTeacherOfClassName?.replaceAll(' ', ' ')}'
                : user.roleLabel),
            if (user.mustChangePassword)
              const Text('Must change password',
                  style: TextStyle(color: AppColors.warning, fontWeight: FontWeight.w600)),
          ],
        ),
        isThreeLine: true,
        trailing: user.id == me.id || user.isAdmin
            ? const Text('You', style: TextStyle(color: AppColors.muted))
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    visualDensity: _tight,
                    padding: const EdgeInsets.all(4),
                    icon: const Icon(Icons.edit_outlined),
                    tooltip: 'Edit ${user.fullName}',
                    onPressed: () => _openForm(existing: user),
                  ),
                  IconButton(
                    visualDensity: _tight,
                    padding: const EdgeInsets.all(4),
                    icon: const Icon(Icons.lock_reset),
                    tooltip: 'Reset password of ${user.fullName}',
                    onPressed: () => _resetPassword(user),
                  ),
                  IconButton(
                    visualDensity: _tight,
                    padding: const EdgeInsets.all(4),
                    icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                    tooltip: 'Delete ${user.fullName}',
                    onPressed: () => _delete(user),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _resetRequestsPanel() {
    final semantic = AppSemanticColors.of(context);
    return FutureBuilder<List<PasswordResetRequestItem>>(
      future: _requestsFuture,
      builder: (context, snapshot) {
        final requests = snapshot.hasData ? snapshot.data! : const <PasswordResetRequestItem>[];
        final isLoading = snapshot.connectionState != ConnectionState.done;
        final hasPending = requests.isNotEmpty;

        return Card(
          key: const Key('passwordResetRequestsCard'),
          color: hasPending ? semantic.warningSurface : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(
              color: hasPending ? semantic.warning : semantic.border,
              width: hasPending ? 1.5 : 1,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_reset,
                          color: hasPending ? semantic.warning : semantic.accent,
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Password reset requests',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    Container(
                      key: const Key('pendingResetCountBadge'),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: hasPending
                            ? semantic.warning.withValues(alpha: 0.18)
                            : semantic.surfaceSubtle,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        isLoading && !snapshot.hasData
                            ? 'Loading...'
                            : '${requests.length} pending',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                          color: hasPending ? semantic.warning : semantic.muted,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      key: const Key('refreshResetRequests'),
                      onPressed: _reloadRequests,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Refresh'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (snapshot.hasError)
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          errorText(snapshot.error!),
                          style: TextStyle(color: semantic.danger),
                        ),
                      ),
                      TextButton(onPressed: _reloadRequests, child: const Text('Retry')),
                    ],
                  )
                else if (isLoading && !snapshot.hasData)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(),
                  )
                else if (requests.isEmpty)
                  Text(
                    'No pending password reset requests.',
                    style: TextStyle(color: semantic.muted),
                  )
                else
                  for (final req in requests) _resetRequestRow(req),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _resetRequestRow(PasswordResetRequestItem req) {
    final semantic = AppSemanticColors.of(context);
    final busy = _busyRequestIds.contains(req.id);
    return Container(
      key: Key('resetRequestRow_${req.id}'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: semantic.surfaceCard,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: semantic.border),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${req.fullName} (${req.loginId})',
                style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
              ),
              const SizedBox(height: 2),
              Text(
                '${req.roleLabel}  •  Requested ${formatTimestamp(req.requestedAt)}',
                style: TextStyle(color: semantic.muted, fontSize: 13),
              ),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: Key('rejectReset_${req.id}'),
                onPressed: busy ? null : () => _rejectResetRequest(req),
                child: const Text('Reject'),
              ),
              FilledButton.icon(
                key: Key('resolveReset_${req.id}'),
                onPressed: busy ? null : () => _resolveResetRequest(req),
                icon: const Icon(Icons.lock_reset, size: 18),
                label: const Text('Reset password'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VerifyIdentityResetDialog extends StatefulWidget {
  final String fullName;
  final String loginId;
  final DateTime? requestedAt;

  const _VerifyIdentityResetDialog({
    required this.fullName,
    required this.loginId,
    this.requestedAt,
  });

  @override
  State<_VerifyIdentityResetDialog> createState() => _VerifyIdentityResetDialogState();
}

class _VerifyIdentityResetDialogState extends State<_VerifyIdentityResetDialog> {
  bool _verified = false;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      icon: const Icon(Icons.verified_user_outlined, color: AppColors.warning, size: 36),
      title: const Text('Verify identity & reset password'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Account: ${widget.fullName} (${widget.loginId})',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (widget.requestedAt != null) ...[
            const SizedBox(height: 4),
            Text(
              'Requested ${formatTimestamp(widget.requestedAt!)}',
              style: const TextStyle(color: AppColors.muted, fontSize: 13),
            ),
          ],
          const SizedBox(height: 12),
          const Text(
            'Confirm that you verified this person through school records or in person '
            'before generating a new temporary password. Their old password will stop working '
            'and the temporary password will be shown only once.',
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const Key('verifyIdentityCheckbox'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _verified,
            onChanged: (v) => setState(() => _verified = v ?? false),
            title: Text(
              'I verified ${widget.fullName} through school records or in person.',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirmVerifiedReset'),
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: _verified ? () => Navigator.pop(context, true) : null,
          child: const Text('Reset password'),
        ),
      ],
    );
  }
}
