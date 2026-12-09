# School Grading System — Semester Project Report

## 1. Introduction and Problem Statement

Schools often collect subject marks using scattered spreadsheets, messaging apps, or paper sheets. Under result-day deadlines, those habits cause recurring errors: unsubmitted drafts are confused with final marks, roster deletions go unnoticed by subject teachers, reminders get buried in chat history, and administrative controls sit beside daily grading screens.

This project solves those problems with one shared MySQL database and REST API serving two separated client applications: a Staff Android app for Teachers, Class Teachers, and the Principal or Vice Principal, and an office Windows PC web package for school administrators.

## 2. Objectives and Scope

### 2.1 Project Objectives

- **Role-separated grading workflow:** keep each role inside its own interface and enforce every boundary on protected API endpoints.
- **Reliable marks lifecycle:** distinguish saved drafts from final submissions, reject stale concurrent updates, and lock marks when results are published.
- **Trackable notifications:** provide live class readiness counts, Class Teacher reminders with read receipts, and automatic 7-day and 2–0-day Result Date alerts.
- **Automated result cards and PDFs:** compute totals, percentages, letter grades, and three-sentence Performance Reviews on the backend and export printable PDFs for Class Teachers.
- **Practical privacy and zero-cost hosting:** keep real student records inside the school backend, send generic text only in FCM pushes, and run within Azure free-tier limits.

### 2.2 Scope and Boundaries

In scope are staff authentication, user/class/subject setup, student roster changes, marks entry and publication, teacher notifications and Android push alerts, PDF result-card generation, and Admin-verified password resets. Out of scope for this release are a student or parent portal, multi-term mark archives (one active exam label applies across current marks), automated SMTP email sending, and self-service account creation.

## 3. Requirements Summary

| Category | Verified System Requirement |
| --- | --- |
| Functional — Auth & Portal Isolation | Separate Staff Android app and Admin web dashboard with server-enforced portal checks ('staff' vs 'admin'), BCrypt password hashes, 8-hour JWT bearer tokens, mandatory password changes after creation or reset, and Admin-verified password resets. |
| Functional — Marks & Publishing | Whole-number validation against Subject MaxMarks, draft saves vs review-before-submit, student-removal notices, publish lock stopping mark/roster edits, and Class Teacher PDF export. |
| Functional — Reviews & Settings | Single active exam name (max 100 chars) and Result Date controlled by VP with optimistic concurrency tokens; saved reviews cleared automatically when marks, subjects, or exam names change. |
| Functional — Notifications | 30-second foreground polling plus Android FCM HTTP v1 pushes; Class Teacher reminders throttled once per 60 minutes while unread; 7-day and 2–0-day deadline alerts (6–3-day daily alerts retired). |
| Non-Functional — Security | HTTPS transport, no plaintext passwords stored or embedded in mailto: links, generic FCM payloads, strict is_demo=1 gate for external Gemini calls, and private offline Android upload signing key. |
| Non-Functional — UI & Cloud Tier | System/Light/Dark appearance setting, zero layout overflow verified down to 320 px width at 1.35x text scale, and hosting on Azure Free F1 + MySQL Burstable B1ms. |

## 4. User Roles and Access Control

UI separation is paired with strict server-side authorization. Every protected controller route uses [Authorize] and validates ClaimTypes.Role alongside resource ownership (for example, checking that a Class Teacher leads the target class or that an assignment belongs to the logged-in teacher). Admin accounts signing into the Staff portal—and Staff accounts signing into the Admin portal—receive HTTP 403 Forbidden from POST /api/auth/login.

| Endpoint Group | Subject Teacher | Class Teacher (Own Class) | Principal / VP | Admin |
| --- | --- | --- | --- | --- |
| Manage Users, Classes, Subjects, Reset Requests | 403 Forbidden | 403 Forbidden | 403 Forbidden | Allowed |
| Add / Delete Students | 403 Forbidden | Allowed (unlocked class) | 403 Forbidden | Allowed (unlocked class) |
| View / Save / Submit Marks | Own assignments only | Own assignments only | 403 Forbidden | 403 Forbidden |
| My Class Tracker & View Results | 403 (other classes) | Allowed (own class) | Allowed (read-only) | Allowed (read-only) |
| Result Card JSON & Generate Review | 403 Forbidden | Allowed + Write Review | View + Write Review | View + Write Review |
| Print / Save PDF & Publish / Unpublish | Disabled | Allowed (complete cards) | Disabled | Disabled |
| Notify Pending Teacher & Sent Receipts | 403 Forbidden | Allowed (own class) | 403 Forbidden | 403 Forbidden |
| Set Exam Name & Result Date | 403 Forbidden | 403 Forbidden | Allowed | 403 Forbidden |

## 5. System Architecture

One Flutter codebase compiles two separate applications: lib/main.dart produces the Android Staff app (com.ibrahimmalik.schoolgradingstaff), and lib/main_admin.dart produces the school-PC Admin web bundle. Both connect over HTTPS to an ASP.NET Core (.NET 10) Web API (8 controllers, 47 HTTP endpoints) running on Azure App Service (Linux Free F1), backed by Azure Database for MySQL 8.4 Flexible Server (Burstable B1ms, 20 GB storage, TLS required).

Supporting services connect cleanly outside client devices: Firebase Cloud Messaging HTTP v1 sends generic push alerts using server-side Azure App Settings; GitHub Actions automates API deployment (deploy-api.yml) and 08:00 PKT daily deadline checks (deadline-reminders.yml via X-Cron-Secret); and GitHub Pages serves the static Privacy Policy HTML at https://ibrahim-malik-05.github.io/School-Grading-App/privacy-policy.html. An optional Google Gemini integration sits behind the synthetic-demo gate inside AiReviewService.cs.

![Figure 1: System architecture showing Staff and Admin portals, Azure API/MySQL, FCM push, and the demo-only Gemini gate.](diagrams/system_architecture.png)

## 6. Database Design

Entity Framework Core 10 (AppDbContext.cs) maps 11 MySQL tables across 9 code-first migrations (InitialCreate through AddPasswordResetRequests). Global query filters exclude soft-deleted users and classes (isDeleted = 1) unless maintenance endpoints opt out via IgnoreQueryFilters(). Unique composite indexes enforce unique roll numbers within each class, unique marks per student/subject, unique class/subject assignments, at most one pending reset request per user (pending_key = 'user:{id}'), and deduplicated notifications (dedup_key).

![Figure 2: Relational schema across all 11 MySQL tables showing primary keys, foreign keys, unique indexes, and delete behaviors.](diagrams/database_erd.png)

| Table | Primary Role & Key Integrity Rules |
| --- | --- |
| users | Staff and Admin accounts (LoginId unique, BCrypt PasswordHash, Role, MustChangePassword, global soft-delete filter isDeleted). |
| classes | Grade/Section records (unique (GradeName, Section), optional ClassTeacherId FK SetNull, IsPublished flag, global isDeleted filter). |
| subjects & teaching_assignments | Subjects (Name unique, MaxMarks 1–1000) and unique (ClassId, SubjectId) assignments storing SubmittedAt. |
| students & marks | Students (unique (ClassId, RollNo), is_demo flag, cached ai_review* fields) and marks (unique (StudentId, SubjectId), Cascade on student delete). |
| student_removals | Audit notice kept when a student is deleted (StudentName, RollNo, RemovedByRole, RemovedAt) for subject teachers. |
| school_settings | Singleton settings row (Id=1) storing ResultDate (DATE), exam_name (VARCHAR 100), and UpdatedByUserId. |
| notifications & device_tokens | Inbox messages and read receipts (dedup_key unique, Cascade on user hard delete) plus FCM tokens keyed by SHA-256 token_hash. |
| password_reset_requests | Staff reset queue enforcing one open pending request per account via unique pending_key ('user:{id}' while pending, NULL once handled). |

## 7. Core Workflows and Key Engineering Decisions

### 7.1 Dual-Entrypoint Portal Separation and Office-PC Packaging

Rather than keeping a portal switch on a single login screen, lib/main.dart and lib/main_admin.dart compile independent navigation trees. tools/package_admin_web.ps1 builds the Admin web bundle, checks that the production Azure URL is embedded and that Staff screens and source maps are excluded, and creates SchoolGradingAdmin-web.zip with a local PowerShell HTTP server on 127.0.0.1:8765–8799.

### 7.2 Optimistic Concurrency and Stale-State Protection

To prevent silent overwrites across concurrent sessions, Result Date updates require expectedResultDate and active exam renames require expectedExamName (final mark submissions also send the reviewed exam name). Stale requests return HTTP 409 (resultDateChanged or examChanged) with no writes. Performance Review saves compute an input Fingerprint across marks, subjects, and exam name before and after generation, rejecting mid-flight edits with 409 reviewInputsChanged.

### 7.3 Synthetic-Demo-Only Gemini Privacy Gate

AiReviewService.cs loads inputs directly from MySQL via ReviewInputs.Read rather than trusting client requests. Real student records (students.is_demo = 0) never leave the backend: ExternalNotAllowedReason allows an external Gemini request only when IsDemo == true AND Ai:ExternalEnabled == true AND Ai:ApiKey is set. Even then, the student name is replaced with [STUDENT] and IDs, roll numbers, exam names, and class names are omitted. CheckAnswer enforces 2–3 plain sentences with no invented topics or repeated percentages/grades, falling back to C# FallbackReview.cs on any failure or rule violation.

### 7.4 Push Notification Design and Daily Reminder Retirement

FcmPushService.cs sends only generic alert text ('You have a new marks reminder. Open the app to view.') plus notificationId, type, and urgent metadata; details stay in MySQL behind authenticated GET /api/notifications requests. Following UI review, 6-to-3-day daily reminders (deadline_daily) were retired in both DeadlineReminders.cs and the Flutter client normalization path so existing database rows stay hidden without inflating unread badges, while 7-day (deadline_one_week), 2–0-day urgent (deadline_urgent), Class Teacher reminders, and sender read receipts stay active.

### 7.5 Verified Password Reset and One-Time Password Delivery

Because the system avoids external SMTP infrastructure, Forgot password? records a rate-limited request in password_reset_requests (returning a non-enumerating 200 OK). The Admin confirms identity offline, ticks the verification checkbox, and creates a one-time random temporary password stored as a BCrypt hash. Open email draft opens a mailto: template containing only a paste placeholder—no password ever enters a URL or log.

## 8. Implementation, UI Polish, and Representative Screens

The Flutter app separates UI widgets from an abstract DataService interface implemented by ApiDataService and swapped for fakes in widget tests. Recent polish added persistent System/Light/Dark themes in SharedPreferences, distinct Staff and Admin icons, bordered Note cards in Notifications, Waiting/Ready student groups in My Class, compact AppBar buttons at 320 px / 1.35x text scale, and in-app Privacy Policy dialogs on Staff login and the drawer.

## 9. Security and Privacy Decisions

- **Credential and key storage:** passwords use BCrypt hashes; JWT keys, MySQL connection strings, Cron secrets, and Firebase service-account JSON stay in Azure App Settings and GitHub Secrets outside Git.
- **On-device storage:** the Staff app keeps its 8-hour JWT in RAM only (cleared on logout or exit), persists theme mode in SharedPreferences, and leaves FCM push tokens and temporary PDF print output to Android platform services.
- **Separate upload signing key:** an RSA 2048-bit PKCS12 upload key (SHA-256 fingerprint 74:44:37:1A:E7:49:28:CB:B3:E8:7B:57:F9:4D:AC:68:AB:70:80:77:50:A2:38:AE:F9:BE:28:DA:CB:52:4B:F6) is stored privately outside Git and outside the shared professor handoff folder, referenced via git-ignored mobile/android/key.properties.
- **Public Privacy Policy:** hosted via GitHub Pages (docs/privacy-policy.html) and reachable inside the Staff app without signing in, accurately matching server logging, FCM payloads, on-device storage, retention, and deletion behavior.

## 10. Testing and Verification Evidence

All counts reported here come directly from test commands run on this codebase or from archived report files committed in the repository, tied to the exact commit when each check ran:

| Check / Suite | When Run & Scope | Observed Result |
| --- | --- | --- |
| dotnet test (api/SchoolGradingApi.Tests) | Run on commit 2fca177 (API code unchanged at b06a866); 14 xUnit test files against disposable MySQL schemas with fake AI. | 103/103 passed, 0 failed, 0 skipped (50s). |
| flutter analyze (mobile/) | Run on commit 15ca38c (mobile Dart code unchanged at b06a866). | No issues found (0 warnings or errors). |
| flutter test (mobile/test/) | Run on commit 15ca38c (mobile Dart code unchanged at b06a866); 11 test files covering auth isolation, concurrency, PDFs, reviews, push deduplication, 320 px / 1.35x layouts, and Privacy Policy UI. | 214/214 passed, 0 failed. |
| Postman / Newman (Azure CLI report, archived) | Archived at commit 0dd58fe in postman/reports/azure_cli_output.txt (before push notification and password-reset features; not re-run on b06a866). | 263 requests, 583 assertions, 0 failures; avg latency 237 ms. |
| Release .aab verification (jarsigner & keytool) | Verified on SchoolGradingStaff-v1.0.0+1-release-signed.aab built from commit 15ca38c (app binary unchanged at b06a866). | jar verified; SHA-256 fingerprint matched; Azure & policy URLs present across all 3 ABIs; 0 debug/secret files. |
| Live GitHub Pages Privacy Policy check | Fetched https://ibrahim-malik-05.github.io/School-Grading-App/privacy-policy.html after pushing commit 2fca177. | HTTP 200 (text/html), verified updated permission and PDF wording. |

## 11. Deployment and Play Store Release Status

The backend runs on Azure App Service (Free F1) with Azure Database for MySQL 8.4 (Burstable B1ms). Pushes changing the api/ directory deploy automatically via .github/workflows/deploy-api.yml, and .github/workflows/deadline-reminders.yml executes daily at 08:00 PKT (03:00 UTC) using configured GitHub repository secrets.

The Admin PC package (SchoolGradingAdmin-web.zip) is built, audited against the Azure API, and smoke-tested in Microsoft Edge. For Android distribution, the release-signed bundle (SchoolGradingStaff-v1.0.0+1-release-signed.aab), 512x512 icon, 1024x500 feature graphic, eight 720x1440 phone screenshots, store listing copy, Admin ZIP, and upload guide are assembled in the professor handoff folder. The supervising professor will complete the Google Play Console upload and Play App Signing setup; the app is not yet on the Play Store.

## 12. Limitations and Future Work

- **Azure Free F1 wake delay:** idle periods cause a ~20–30 second delay on the first request; moving to a paid App Service Plan removes this cold start.
- **Single active exam label:** one school-wide exam name applies to all current marks rather than archiving separate historical terms.
- **Manual temporary-password delivery:** Admins verify identity offline and paste one-time temporary passwords into email drafts or offline messages rather than relying on an SMTP server.
- **No student or parent login:** only Staff and Administrators authenticate; students receive printed or exported PDF result cards.
- **Remaining Play Console tasks:** Data safety declarations, IARC content rating, reviewer App access credentials, and closed testing (if required by the Play Console account) remain for the professor's Play Console upload.

## 13. Conclusion

The School Grading System separates office administration from mobile grading while backing both with one MySQL database and ASP.NET Core API. Server-side role checks, optimistic concurrency checks on marks, exam names, and Result Dates, generic push payloads, and the synthetic-demo AI gate keep student records predictable and protected. The API passed 103 of 103 tests, and the Flutter app passed 214 of 214 tests. The signed Android bundle passed signature and embedded-URL checks. Live checks of the Staff app, Admin dashboard, and privacy policy were completed separately. The project is ready for the professor's Google Play upload and school office setup.

## 14. References

- **Flutter Documentation:** https://docs.flutter.dev/
- **Dart Language Documentation:** https://dart.dev/guides
- **ASP.NET Core Documentation (.NET 10):** https://learn.microsoft.com/en-us/aspnet/core/
- **Entity Framework Core Documentation:** https://learn.microsoft.com/en-us/ef/core/
- **MySQL 8.4 Reference Manual:** https://dev.mysql.com/doc/refman/8.4/en/
- **Microsoft Azure App Service & Azure Database for MySQL:** https://learn.microsoft.com/en-us/azure/
- **Firebase Cloud Messaging HTTP v1 API:** https://firebase.google.com/docs/cloud-messaging/send-message
- **Android App Bundle & Google Play App Signing:** https://developer.android.com/guide/app-bundle
- **BCrypt.Net-Next Library:** https://github.com/BcryptNet/bcrypt.net
