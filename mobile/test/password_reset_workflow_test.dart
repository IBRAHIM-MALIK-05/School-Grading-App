// test/password_reset_workflow_test.dart
// Verifies the Staff forgot-password request flow and Admin verification-gated
// reset/reject dashboard UI, including zero Gmail promises or drafts.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:school_grading_app/main.dart';
import 'package:school_grading_app/main_admin.dart';
import 'package:school_grading_app/models/account.dart';
import 'package:school_grading_app/models/app_user.dart';
import 'package:school_grading_app/models/school_class.dart';
import 'package:school_grading_app/screens/admin/admin_home_screen.dart';
import 'package:school_grading_app/screens/admin/create_account_screen.dart';
import 'package:school_grading_app/screens/admin/credentials_dialog.dart';
import 'package:school_grading_app/services/app_exception.dart';
import 'package:school_grading_app/services/current_service.dart';
import 'package:school_grading_app/services/data_service.dart';
import 'package:school_grading_app/widgets/app_theme.dart';

const _adminUser = AppUser(
  id: 1,
  fullName: 'School Admin',
  loginId: 'admin@school.com',
  role: 'admin',
);

const _maryamUser = AppUser(
  id: 5,
  fullName: 'Teacher Maryam',
  loginId: 'maryam@school.com',
  role: 'teacher',
  classTeacherOfClassId: 3,
  classTeacherOfClassName: 'Class 9 - A',
);

const _usmanUser = AppUser(
  id: 6,
  fullName: 'Teacher Usman',
  loginId: 'usman@school.com',
  role: 'teacher',
  classTeacherOfClassId: 4,
  classTeacherOfClassName: 'Class 9 - B',
);

class _FakeResetService implements DataService {
  static const genericConfirmation =
      'If this account exists, your request has been sent to the school Admin.';

  AppUser? _me;
  final List<String> submittedLoginIds = [];
  bool throttleRequests = false;

  int requestLoadCount = 0;
  final List<int> rejectedIds = [];
  final List<(int, bool)> resolvedCalls = [];
  final List<(int, bool)> manualResetCalls = [];

  List<PasswordResetRequestItem> pendingRequests = [
    PasswordResetRequestItem(
      id: 101,
      userId: 5,
      fullName: 'Teacher Maryam',
      loginId: 'maryam@school.com',
      role: 'teacher',
      classTeacherOfClassName: 'Class 9 - A',
      contactEmail: 'maryam@gmail.com',
      requestedAt: DateTime(2026, 12, 8, 14, 20),
    ),
    PasswordResetRequestItem(
      id: 102,
      userId: 6,
      fullName: 'Teacher Usman',
      loginId: 'usman@school.com',
      role: 'teacher',
      classTeacherOfClassName: 'Class 9 - B',
      contactEmail: 'usman@gmail.com',
      requestedAt: DateTime(2026, 12, 8, 13, 05),
    ),
  ];

  @override
  AppUser? get currentUser => _me;

  @override
  Future<String> requestPasswordReset(String loginId) async {
    submittedLoginIds.add(loginId);
    if (throttleRequests) {
      throw AppException(429,
          'Too many password reset requests. Please wait a few minutes and try again.');
    }
    return genericConfirmation;
  }

  @override
  Future<List<AppUser>> getUsers() async => const [_adminUser, _maryamUser, _usmanUser];

  @override
  Future<List<PasswordResetRequestItem>> getPasswordResetRequests() async {
    requestLoadCount++;
    return List.of(pendingRequests);
  }

  @override
  Future<void> rejectPasswordResetRequest(int requestId) async {
    rejectedIds.add(requestId);
    pendingRequests.removeWhere((r) => r.id == requestId);
  }

  @override
  Future<Credentials> resolvePasswordResetRequest(int requestId,
      {required bool verifiedIdentity}) async {
    resolvedCalls.add((requestId, verifiedIdentity));
    final req = pendingRequests.firstWhere((r) => r.id == requestId);
    pendingRequests.removeWhere((r) => r.id == requestId);
    return Credentials(
      fullName: req.fullName,
      loginId: req.loginId,
      temporaryPassword: 'Temp#Reset99',
      contactEmail: req.contactEmail,
    );
  }

  @override
  Future<Credentials> resetPassword(int userId, {required bool verifiedIdentity}) async {
    manualResetCalls.add((userId, verifiedIdentity));
    final user = (await getUsers()).firstWhere((u) => u.id == userId);
    pendingRequests.removeWhere((r) => r.userId == userId);
    return Credentials(
      fullName: user.fullName,
      loginId: user.loginId,
      temporaryPassword: 'Manual#Temp77',
      contactEmail: user.contactEmail,
    );
  }

  @override
  Future<SchoolOverview> getOverview() async => const SchoolOverview(
        sections: 0,
        students: 0,
        teachers: 2,
        cardsReady: 0,
        pendingSubjects: 0,
        classes: [],
      );

  @override
  Future<List<SubjectInfo>> getSubjects() async => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} is not used here');
}

void main() {
  late _FakeResetService fake;

  setUp(() {
    fake = _FakeResetService();
    dataService = fake;
    credentialsEmailLauncherOverride = null;
  });

  tearDown(() {
    credentialsEmailLauncherOverride = null;
  });

  Future<void> setSize(WidgetTester t, double width, double height) async {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1.0;
    addTearDown(t.view.reset);
  }

  group('Staff forgot password flow', () {
    for (final width in [320.0, 390.0]) {
      testWidgets('submits known and unknown IDs with identical confirmation at ${width.toInt()} px',
          (t) async {
        await setSize(t, width, 740);
        await t.pumpWidget(const StaffApp());
        await t.pumpAndSettle();

        for (final inputId in ['maryam@school.com', 'unknown.user@school.com']) {
          await t.tap(find.text('Forgot password?'));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);

          // Must never promise Gmail messages
          expect(find.textContaining('Gmail', findRichText: true), findsNothing);

          // Blank submit stays open with validation message
          await t.enterText(find.byKey(const Key('forgotPasswordLoginId')), '');
          await t.tap(find.byKey(const Key('forgotPasswordSubmit')));
          await t.pumpAndSettle();
          expect(find.text('Please enter your Login ID.'), findsOneWidget);

          await t.enterText(find.byKey(const Key('forgotPasswordLoginId')), inputId);
          await t.tap(find.byKey(const Key('forgotPasswordSubmit')));
          await t.pumpAndSettle();

          expect(t.takeException(), isNull);
          expect(find.byIcon(Icons.mark_email_read_outlined), findsNothing);
          expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
          expect(
            find.text('If this account exists, your request has been sent to the school Admin.'),
            findsOneWidget,
          );
          expect(find.textContaining('Gmail'), findsNothing);

          await t.tap(find.text('Done'));
          await t.pumpAndSettle();
        }

        expect(fake.submittedLoginIds, ['maryam@school.com', 'unknown.user@school.com']);
      });
    }
  });

  group('Admin dashboard password reset workflow', () {
    testWidgets('shows pending requests, Refresh, Reject, verified Reset, and once-only credentials without Gmail draft',
        (t) async {
      await setSize(t, 1280, 800);
      fake._me = _adminUser;

      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const AdminHomeScreen()));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);

      // Prominent panel with count, requester, role, and formatted request time
      expect(find.byKey(const Key('passwordResetRequestsCard')), findsOneWidget);
      expect(find.text('Password reset requests'), findsOneWidget);
      expect(find.text('2 pending'), findsOneWidget);
      expect(find.text('Teacher Maryam (maryam@school.com)'), findsOneWidget);
      expect(find.textContaining('8 Dec, 14:20'), findsOneWidget);

      // Refresh reloads pending list
      final loadsBeforeRefresh = fake.requestLoadCount;
      await t.tap(find.byKey(const Key('refreshResetRequests')));
      await t.pumpAndSettle();
      expect(fake.requestLoadCount, loadsBeforeRefresh + 1);

      // Reject second request (#102) without calling reset
      await t.tap(find.byKey(const Key('rejectReset_102')));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Reject'));
      await t.pumpAndSettle();

      expect(fake.rejectedIds, [102]);
      expect(fake.resolvedCalls, isEmpty);
      expect(find.text('1 pending'), findsOneWidget);
      expect(find.text('Teacher Usman (usman@school.com)'), findsNothing);

      // Reset first request (#101): confirm button stays disabled until verified checkbox ticked
      await t.tap(find.byKey(const Key('resolveReset_101')));
      await t.pumpAndSettle();

      FilledButton confirmBtn() =>
          t.widget<FilledButton>(find.byKey(const Key('confirmVerifiedReset')));
      expect(confirmBtn().onPressed, isNull);

      await t.tap(find.byKey(const Key('verifyIdentityCheckbox')));
      await t.pumpAndSettle();
      expect(confirmBtn().onPressed, isNotNull);

      await t.tap(find.byKey(const Key('confirmVerifiedReset')));
      await t.pumpAndSettle();

      expect(fake.resolvedCalls, [(101, true)]);

      // Once-only credentials dialog appears with temporary password, Copy, Open email draft, Done, and ZERO Gmail draft
      Uri? launchedDraftUri;
      credentialsEmailLauncherOverride = (uri) async {
        launchedDraftUri = uri;
        return true;
      };

      expect(find.text('Password reset'), findsOneWidget);
      expect(find.text('Temp#Reset99'), findsOneWidget);
      expect(find.byKey(const Key('copyCredentialsButton')), findsOneWidget);
      expect(find.byKey(const Key('copyPasswordOnlyButton')), findsOneWidget);
      expect(find.byKey(const Key('openEmailDraftButton')), findsOneWidget);
      expect(find.byKey(const Key('noEmailNotice')), findsNothing);
      expect(find.textContaining('trusted school channel'), findsOneWidget);
      expect(find.text('Open Gmail draft'), findsNothing);
      expect(find.textContaining('Gmail'), findsNothing);

      // Tapping Open email draft builds a safe mailto: URI without the temporary password and keeps the dialog open
      await t.tap(find.byKey(const Key('openEmailDraftButton')));
      await t.pumpAndSettle();

      expect(launchedDraftUri, isNotNull);
      expect(launchedDraftUri!.scheme, 'mailto');
      expect(launchedDraftUri!.path, 'maryam@gmail.com');
      final decodedDraft = Uri.decodeFull(launchedDraftUri.toString());
      expect(decodedDraft, contains('maryam@school.com'));
      expect(decodedDraft, contains('[paste from the Admin credentials dialog]'));
      expect(launchedDraftUri.toString(), isNot(contains('Temp#Reset99')));
      expect(decodedDraft, isNot(contains('Temp#Reset99')));
      // Dialog stays open with the password visible so the Admin can paste it into the draft
      expect(find.text('Temp#Reset99'), findsOneWidget);
      expect(find.textContaining('Paste the temporary password from this dialog'), findsOneWidget);

      await t.tap(find.text('Done'));
      await t.pumpAndSettle();

      expect(find.text('0 pending'), findsOneWidget);
      expect(find.text('No pending password reset requests.'), findsOneWidget);
    });

    testWidgets('manual user reset requires verification confirmation and AdminLoginScreen shows custom Admin icon',
        (t) async {
      await setSize(t, 1280, 800);

      // Admin login displays the dedicated Admin icon asset (not the plain icon)
      await t.pumpWidget(const AdminApp());
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.byKey(const Key('adminBrandLogo')), findsOneWidget);

      // Staff login keeps its Staff icon (no Admin brand logo)
      await t.pumpWidget(const StaffApp());
      await t.pumpAndSettle();
      expect(find.byKey(const Key('adminBrandLogo')), findsNothing);

      // Admin UsersTab manual reset row button requires identity confirmation
      fake._me = _adminUser;
      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const AdminHomeScreen()));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('adminSidebarLogo')), findsOneWidget);

      await t.tap(find.byTooltip('More actions for Teacher Maryam'));
      await t.pumpAndSettle();
      expect(fake.manualResetCalls, isEmpty);
      await t.tap(find.widgetWithText(PopupMenuItem<String>, 'Reset password'));
      await t.pumpAndSettle();
      expect(fake.manualResetCalls, isEmpty);

      FilledButton confirmBtn() =>
          t.widget<FilledButton>(find.byKey(const Key('confirmVerifiedReset')));
      expect(confirmBtn().onPressed, isNull);
      await t.tap(find.byKey(const Key('verifyIdentityCheckbox')));
      await t.pumpAndSettle();
      expect(confirmBtn().onPressed, isNotNull);

      await t.tap(find.byKey(const Key('confirmVerifiedReset')));
      await t.pumpAndSettle();

      expect(fake.manualResetCalls, [(5, true)]);
      // Teacher Maryam's AppUser record has no saved contactEmail -> shows trusted-channel notice and no email-draft button
      expect(find.text('Manual#Temp77'), findsOneWidget);
      expect(find.byKey(const Key('copyCredentialsButton')), findsOneWidget);
      expect(find.byKey(const Key('copyPasswordOnlyButton')), findsOneWidget);
      expect(find.byKey(const Key('openEmailDraftButton')), findsNothing);
      expect(find.byKey(const Key('noEmailNotice')), findsOneWidget);
      expect(find.textContaining('No email address is saved for this account.'), findsOneWidget);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
    });

    testWidgets('shows fallback message if email client cannot open and handles blank email safely', (t) async {
      await setSize(t, 1024, 768);

      // Saved email when mail client returns false
      credentialsEmailLauncherOverride = (_) async => false;
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCredentialsDialog(
                  context,
                  const Credentials(
                    fullName: 'Teacher Ali',
                    loginId: 'ali@school.com',
                    temporaryPassword: 'Temp#Password1',
                    contactEmail: 'ali.teacher@example.org',
                  ),
                  isReset: true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Open'));
      await t.pumpAndSettle();

      await t.tap(find.byKey(const Key('openEmailDraftButton')));
      await t.pumpAndSettle();
      expect(find.textContaining('Could not open an email draft.'), findsOneWidget);
      expect(find.text('Temp#Password1'), findsOneWidget);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();

      // Blank-whitespace contactEmail is treated as no saved email
      await t.pumpWidget(
        MaterialApp(
          theme: buildAppTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showCredentialsDialog(
                  context,
                  const Credentials(
                    fullName: 'Teacher Blank',
                    loginId: 'blank@school.com',
                    temporaryPassword: 'Temp#Password2',
                    contactEmail: '   ',
                  ),
                  isReset: true,
                ),
                child: const Text('OpenBlank'),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('OpenBlank'));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('openEmailDraftButton')), findsNothing);
      expect(find.byKey(const Key('noEmailNotice')), findsOneWidget);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
    });

    testWidgets('CreateAccountScreen no longer promises sending login details by Gmail', (t) async {
      await setSize(t, 900, 800);
      fake._me = _adminUser;

      await t.pumpWidget(MaterialApp(theme: buildAppTheme(), home: const CreateAccountScreen()));
      await t.pumpAndSettle();

      expect(find.text('Gmail (to send login details)'), findsNothing);
      expect(find.text('Contact email'), findsOneWidget);
    });
  });
}
