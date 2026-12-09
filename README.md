# School Grading App

School Grading App helps school staff manage marks, track class progress, and prepare result cards. Teachers and the Principal or Vice Principal use the Android Staff app. School administrators use a separate dashboard on a school PC. Both connect to the same ASP.NET Core API and MySQL database.

The Staff app is prepared for Google Play submission. It has **not** been published on the Play Store yet.

## What staff can do

| Role | Main tasks |
| --- | --- |
| Subject Teacher | Save draft marks, review and submit marks, and read reminders. |
| Class Teacher | Track submissions for their class, send reminders to subject teachers, manage students, publish results, and print completed result cards as PDFs. |
| Principal / Vice Principal | Set the active exam and result date, follow school-wide progress, and view result cards. |
| Administrator | Manage accounts, classes, subjects, students, and password reset requests in the separate Admin dashboard. |

The app includes saved Performance Reviews on result cards, read receipts for teacher reminders, and Android push notifications. Staff can choose System, Light, or Dark appearance. Automatic result-date reminders are sent at seven days and again when two days or fewer remain.

## How it is organized

```text
Staff Android app ─┐
                   ├── ASP.NET Core API ── MySQL
Admin web dashboard┘           │
                               └── Firebase Cloud Messaging
```

| Path | Contents |
| --- | --- |
| [`mobile/`](mobile/) | Flutter Staff app and separate Admin web entry point |
| [`api/`](api/) | ASP.NET Core API, EF Core migrations, and API tests |
| [`database/`](database/) | SQL exports and migration scripts |
| [`postman/`](postman/) | API collection, environments, and Newman runner |
| [`docs/`](docs/) | User manuals, semester project report, diagrams, database guide, and privacy policy |
| [`tools/package_admin_web.ps1`](tools/package_admin_web.ps1) | Builds the school-PC Admin package |

The Staff and Admin interfaces have separate login screens and builds. The API also checks roles on protected endpoints; hiding a screen is not the access control.

## Documentation

- [Staff User Manual](docs/STAFF_USER_MANUAL.md) — guide for Teachers, Class Teachers, and the Principal or Vice Principal using the Android app.
- [Admin User Manual](docs/ADMIN_USER_MANUAL.md) — setup and daily operations guide for the school office PC dashboard.
- [Semester Project Report](docs/SEMESTER_PROJECT_REPORT.md) — architecture, database design, security decisions, testing evidence, and release status.

## Run from source

### Staff app

Install Flutter and the Android SDK, then place your own Firebase Android configuration at `mobile/android/app/google-services.json`. That file is ignored by Git.

From the repository root:

```powershell
cd mobile
flutter pub get
flutter run -t lib/main.dart --dart-define=API_BASE_URL=https://school-grading-api-bcgi.azurewebsites.net/api
```

Use a Staff account provided by the school administrator. The Admin account belongs in the separate Admin dashboard.

### Admin dashboard

On Windows, run this from the repository root:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/package_admin_web.ps1
```

The script creates `mobile/build/release_packages/SchoolGradingAdmin-web.zip`. Extract the ZIP to a permanent folder on the school PC, run `Create-DesktopShortcut.ps1`, then open **School Grading Admin** from the desktop. The launcher serves the Admin web app locally and connects it to the Azure API. Admin credentials and server-side role checks control access; the shortcut itself does not lock the dashboard to one computer.

### API and database

The API targets .NET 10 and uses MySQL. Configure `ConnectionStrings__DefaultConnection` for your database, apply the EF Core migrations, then run:

```powershell
dotnet run --project api/SchoolGradingApi/SchoolGradingApi.csproj --launch-profile http
```

The local Swagger UI is at `http://localhost:5080/swagger`. See the [database guide](docs/DATABASE_GUIDE_LOCAL_AND_CLOUD.md) and [database scripts](database/README.md) for schema setup and local/cloud details. Keep database passwords, Firebase service-account credentials, and Android signing files outside Git.

## Check the project

From the repository root:

```powershell
dotnet test api/SchoolGradingApi.Tests/SchoolGradingApi.Tests.csproj
cd mobile
flutter analyze
flutter test
```

API tests use a disposable local database. The [Postman guide](postman/README.md) covers the full API collection and Newman runs.

## Deployment and privacy

The API runs on Azure App Service with Azure Database for MySQL. The Android app and Admin package connect to that API; the database must be running for logins and data screens to work. The scheduled [result-date workflow](.github/workflows/deadline-reminders.yml) calls the API for automatic reminders.

Android push delivery uses Firebase Cloud Messaging. Push messages contain generic text; notification details are loaded from the authenticated inbox. Real student Performance Reviews are generated on the school backend. External Gemini calls are restricted to synthetic demo records when explicitly enabled.

The signed Android App Bundle for `com.ibrahimmalik.schoolgradingstaff` and its Play Store materials are prepared separately for the professor's Play Console upload. Release signing keys and Firebase private credentials are not in this public repository.

Read the [privacy policy](https://ibrahim-malik-05.github.io/School-Grading-App/privacy-policy.html) for the app's data handling and contact details.
