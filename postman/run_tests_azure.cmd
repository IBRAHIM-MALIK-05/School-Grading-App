@echo off
REM Runs every Postman test against the LIVE API on Azure App Service with Newman
REM and writes an HTML report to postman\reports\azure_test_report.html
REM Before running: the Azure MySQL server must be started (Portal > Start).

set ROOT=%~dp0..
set PATH=%ROOT%\tools\node\node-v26.13.1-win-x64;%PATH%
set BASE=https://school-grading-api-bcgi.azurewebsites.net

REM No wake-up request: the collection's first request measures the cold start itself (coldStartMs).
REM The Free (F1) plan sleeps when idle; a cold start took about 50 seconds, so requests may take up to 120 s.

cd /d "%ROOT%\tools\postman-runner"
call npx newman run "%ROOT%\postman\SchoolGrading.postman_collection.json" ^
  -e "%ROOT%\postman\SchoolGrading_Azure.postman_environment.json" ^
  --timeout-request 120000 ^
  -r cli,htmlextra ^
  --reporter-htmlextra-omitHeaders Authorization ^
  --reporter-htmlextra-export "%ROOT%\postman\reports\azure_test_report.html" ^
  --reporter-htmlextra-title "School Grading API - Azure test report" ^
  --reporter-htmlextra-browserTitle "School Grading API tests (Azure)"

set RESULT=%ERRORLEVEL%

REM Remove every JWT (login token) from the HTML report - it is committed to a public repo
node "%ROOT%\postman\redact_tokens.js" "%ROOT%\postman\reports\azure_test_report.html"

echo.
echo Report: %ROOT%\postman\reports\azure_test_report.html
exit /b %RESULT%
