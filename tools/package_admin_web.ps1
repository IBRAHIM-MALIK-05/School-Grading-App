<#
.SYNOPSIS
Rebuilds the standalone School Grading Admin web dashboard package from tracked source.

.DESCRIPTION
Builds mobile/lib/main_admin.dart with API_BASE_URL set at compile time, copies it into
mobile/build/release_packages/SchoolGradingAdmin-web/, generates launcher scripts and
desktop shortcut helper, compresses SchoolGradingAdmin-web.zip, and audits the bundle.
#>
param(
  [string]$ApiBaseUrl = 'https://school-grading-api-bcgi.azurewebsites.net/api',
  [string]$OutputRoot = ''
)

$ErrorActionPreference = 'Stop'

$repoRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..'))
$mobileDir = Join-Path $repoRoot 'mobile'
if (-not (Test-Path (Join-Path $mobileDir 'lib\main_admin.dart'))) {
  throw "Missing mobile/lib/main_admin.dart under $repoRoot"
}

if ([string]::IsNullOrWhiteSpace($OutputRoot)) {
  $OutputRoot = Join-Path $mobileDir 'build\release_packages'
} else {
  $OutputRoot = [System.IO.Path]::GetFullPath($OutputRoot)
}

Write-Host "Building Admin web bundle for API_BASE_URL=$ApiBaseUrl ..."
Push-Location $mobileDir
try {
  & flutter build web -t lib/main_admin.dart --release --dart-define="API_BASE_URL=$ApiBaseUrl" -o build/web_admin
  if ($LASTEXITCODE -ne 0) {
    throw "flutter build web failed with exit code $LASTEXITCODE"
  }
} finally {
  Pop-Location
}

$webBuildDir = Join-Path $mobileDir 'build\web_admin'
$packageDir = Join-Path $OutputRoot 'SchoolGradingAdmin-web'
$packageWebDir = Join-Path $packageDir 'web'
$zipPath = Join-Path $OutputRoot 'SchoolGradingAdmin-web.zip'

New-Item -ItemType Directory -Force -Path $OutputRoot | Out-Null
if (Test-Path $packageDir) {
  Remove-Item -Recurse -Force $packageDir
}
New-Item -ItemType Directory -Force -Path $packageWebDir | Out-Null

Copy-Item -Path (Join-Path $webBuildDir '*') -Destination $packageWebDir -Recurse -Force

# Update page title and web app manifest identity to School Grading Admin.
$indexHtmlPath = Join-Path $packageWebDir 'index.html'
$indexHtml = [System.IO.File]::ReadAllText($indexHtmlPath, [System.Text.Encoding]::UTF8)
$indexHtml = [regex]::Replace($indexHtml, '<title>.*?</title>', '<title>School Grading Admin</title>')
$indexHtml = [regex]::Replace(
  $indexHtml,
  '<meta name="apple-mobile-web-app-title" content="[^"]*">',
  '<meta name="apple-mobile-web-app-title" content="School Grading Admin">'
)
[System.IO.File]::WriteAllText($indexHtmlPath, $indexHtml, [System.Text.UTF8Encoding]::new($false))

$manifestPath = Join-Path $packageWebDir 'manifest.json'
if (Test-Path $manifestPath) {
  $manifestRaw = [System.IO.File]::ReadAllText($manifestPath, [System.Text.Encoding]::UTF8)
  $manifestObj = $manifestRaw | ConvertFrom-Json
  $manifestObj.name = 'School Grading Admin'
  $manifestObj.short_name = 'School Grading Admin'
  $manifestOut = $manifestObj | ConvertTo-Json -Depth 10
  [System.IO.File]::WriteAllText($manifestPath, $manifestOut, [System.Text.UTF8Encoding]::new($false))
}

$launcherPs1 = @'
param(
  [int]$Port = 8765,
  [switch]$NoBrowser
)

$ErrorActionPreference = 'Stop'
$webRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot 'web'))
if (-not (Test-Path (Join-Path $webRoot 'index.html'))) {
  throw "Missing web bundle under $webRoot"
}

$mimeTypes = @{
  '.html' = 'text/html; charset=utf-8'
  '.js'   = 'application/javascript; charset=utf-8'
  '.mjs'  = 'application/javascript; charset=utf-8'
  '.wasm' = 'application/wasm'
  '.json' = 'application/json; charset=utf-8'
  '.css'  = 'text/css; charset=utf-8'
  '.png'  = 'image/png'
  '.jpg'  = 'image/jpeg'
  '.svg'  = 'image/svg+xml'
  '.ico'  = 'image/x-icon'
  '.otf'  = 'font/otf'
  '.ttf'  = 'font/ttf'
  '.woff' = 'font/woff'
  '.woff2'= 'font/woff2'
  '.txt'  = 'text/plain; charset=utf-8'
}

$listener = $null
$chosenPort = $null
foreach ($candidate in ($Port..($Port + 34))) {
  $l = [System.Net.HttpListener]::new()
  $l.Prefixes.Add("http://127.0.0.1:$candidate/")
  try {
    $l.Start()
    $listener = $l
    $chosenPort = $candidate
    break
  } catch {
    $l.Close()
  }
}
if ($null -eq $listener) {
  throw "Could not bind a local loopback port starting at $Port."
}

$url = "http://127.0.0.1:$chosenPort/"
Write-Host "School Grading Admin serving at $url"

$browserProc = $null
if (-not $NoBrowser) {
  $edgePaths = @(
    "${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe",
    "${env:ProgramFiles}\Microsoft\Edge\Application\msedge.exe"
  )
  $chromePaths = @(
    "${env:ProgramFiles}\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe"
  )
  $exe = ($edgePaths + $chromePaths | Where-Object { Test-Path $_ } | Select-Object -First 1)
  $profileDir = Join-Path $env:LOCALAPPDATA 'SchoolGradingAdminWebProfile'
  if ($exe) {
    $browserProc = Start-Process -FilePath $exe -ArgumentList @(
      "--app=$url",
      '--window-size=1280,800',
      "--user-data-dir=`"$profileDir`""
    ) -PassThru
  } else {
    Start-Process $url
  }
}

try {
  while ($listener.IsListening) {
    if ($null -ne $browserProc -and $browserProc.HasExited) {
      # Keep alive briefly only if another app window already holds the dedicated profile
      Start-Sleep -Milliseconds 300
      $activeProfile = Get-CimInstance Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.CommandLine -like '*SchoolGradingAdminWebProfile*' }
      if (-not $activeProfile) { break }
    }

    $task = $listener.GetContextAsync()
    while (-not $task.Wait(400)) {
      if ($null -ne $browserProc -and $browserProc.HasExited) {
        $activeProfile = Get-CimInstance Win32_Process -Filter "Name='msedge.exe' OR Name='chrome.exe'" -ErrorAction SilentlyContinue |
          Where-Object { $_.CommandLine -like '*SchoolGradingAdminWebProfile*' }
        if (-not $activeProfile) { break }
      }
    }
    if (-not $task.IsCompleted) { break }

    $ctx = $task.GetAwaiter().GetResult()
    $reqPath = [Uri]::UnescapeDataString($ctx.Request.Url.AbsolutePath.TrimStart('/'))
    $rel = $reqPath.Replace('/', '\')
    $fullPath = if ([string]::IsNullOrEmpty($rel)) {
      Join-Path $webRoot 'index.html'
    } else {
      [System.IO.Path]::GetFullPath((Join-Path $webRoot $rel))
    }

    if (-not $fullPath.StartsWith($webRoot, [StringComparison]::OrdinalIgnoreCase) -or -not (Test-Path $fullPath -PathType Leaf)) {
      if ($rel -match '\.[^\\]+$') {
        $ctx.Response.StatusCode = 404
        $ctx.Response.Close()
        continue
      }
      $fullPath = Join-Path $webRoot 'index.html'
    }

    $ext = [System.IO.Path]::GetExtension($fullPath).ToLowerInvariant()
    $ctx.Response.ContentType = if ($mimeTypes.ContainsKey($ext)) { $mimeTypes[$ext] } else { 'application/octet-stream' }
    $ctx.Response.Headers['Cache-Control'] = 'no-cache'
    $bytes = [System.IO.File]::ReadAllBytes($fullPath)
    $ctx.Response.ContentLength64 = $bytes.Length
    if ($ctx.Request.HttpMethod -ne 'HEAD') {
      $ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
    }
    $ctx.Response.OutputStream.Close()
  }
} finally {
  if ($listener.IsListening) { $listener.Stop() }
  $listener.Close()
}
'@

$launcherBat = @'
@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0Launch-SchoolGradingAdmin.ps1"
'@

$shortcutPs1 = @'
param(
  [string]$OutputPath = ''
)

$ErrorActionPreference = 'Stop'
if ([string]::IsNullOrWhiteSpace($OutputPath)) {
  $desktop = [Environment]::GetFolderPath('Desktop')
  $OutputPath = Join-Path $desktop 'School Grading Admin.lnk'
}

$target = Join-Path $PSScriptRoot 'Launch-SchoolGradingAdmin.bat'
if (-not (Test-Path $target)) {
  throw "Launcher not found: $target"
}

$wsh = New-Object -ComObject WScript.Shell
$sc = $wsh.CreateShortcut($OutputPath)
$sc.TargetPath = $target
$sc.WorkingDirectory = $PSScriptRoot
$sc.Description = 'School Grading Admin Dashboard'
$sc.WindowStyle = 7
$sc.Save()
Write-Output "Created shortcut: $OutputPath -> $target"
'@

$readmeTxt = @'
School Grading Admin Dashboard — School PC Setup
================================================

1. Extract this entire ZIP folder to a permanent location on the school PC
   (for example: C:\SchoolGradingAdmin\).
   Do NOT copy only one file — keep web\, Launch-SchoolGradingAdmin.ps1,
   and Launch-SchoolGradingAdmin.bat together in the same folder.

2. Create the Desktop shortcut:
   Right-click Create-DesktopShortcut.ps1 -> "Run with PowerShell"
   (or run in PowerShell from this folder: .\Create-DesktopShortcut.ps1).
   This creates "School Grading Admin" on the PC Desktop.

3. Open the Admin Dashboard:
   Double-click "School Grading Admin" on the Desktop.
   It serves the local web bundle over loopback (127.0.0.1) in a standalone
   Microsoft Edge window and connects directly to the production Azure API:
   __API_BASE_URL__

Requirements on the School PC:
- Windows 10 / Windows 11 with built-in PowerShell and Microsoft Edge (or Chrome)
- Internet access to __API_BASE_URL__
- No Flutter SDK, Visual Studio, or database server installation required.

Security Note:
- This desktop shortcut opens a separate Admin web build that contains only Admin
  login/screens, keeping Admin UI out of the Staff app.
- The shortcut and local web package do NOT by themselves restrict access to one
  physical PC: actual access control is enforced by the Admin login credentials,
  the server's portal="admin" login check, and server-side JWT role checks
  (Teacher/VP tokens receive HTTP 403 on every Admin endpoint).
'@.Replace('__API_BASE_URL__', $ApiBaseUrl)

[System.IO.File]::WriteAllText((Join-Path $packageDir 'Launch-SchoolGradingAdmin.ps1'), $launcherPs1, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $packageDir 'Launch-SchoolGradingAdmin.bat'), $launcherBat, [System.Text.Encoding]::ASCII)
[System.IO.File]::WriteAllText((Join-Path $packageDir 'Create-DesktopShortcut.ps1'), $shortcutPs1, [System.Text.UTF8Encoding]::new($false))
[System.IO.File]::WriteAllText((Join-Path $packageDir 'README_SCHOOL_PC.txt'), $readmeTxt, [System.Text.UTF8Encoding]::new($false))

# Audit packaged web bundle before archiving.
$mainDartJsPath = Join-Path $packageWebDir 'main.dart.js'
if (-not (Test-Path $mainDartJsPath)) {
  throw "Missing packaged main.dart.js at $mainDartJsPath"
}
$mainDartJs = [System.IO.File]::ReadAllText($mainDartJsPath, [System.Text.Encoding]::UTF8)

if (-not $mainDartJs.Contains($ApiBaseUrl)) {
  throw "Audit failed: packaged main.dart.js does not contain expected API_BASE_URL ($ApiBaseUrl)."
}

if ($ApiBaseUrl -notmatch 'localhost|127\.0\.0\.1') {
  $localMatches = Get-ChildItem -Path $packageWebDir -Recurse -File |
    Select-String -Pattern 'localhost:5080|127\.0\.0\.1:5080' -SimpleMatch:$false
  if ($localMatches) {
    throw "Audit failed: localhost:5080 / 127.0.0.1:5080 found in packaged web bundle."
  }
}

$forbiddenFiles = Get-ChildItem -Path $packageDir -Recurse -File | Where-Object {
  $_.Name -eq '.env' -or
  $_.Name -like '*.local.json' -or
  $_.Extension -in @('.map', '.pdb', '.xml')
}
if ($forbiddenFiles) {
  $names = ($forbiddenFiles | ForEach-Object { $_.FullName }) -join ', '
  throw "Audit failed: forbidden/debug files present in package: $names"
}

foreach ($staffMarker in @('Teacher Dashboard', 'Vice Principal Dashboard', 'Class Teacher Dashboard')) {
  if ($mainDartJs.Contains($staffMarker)) {
    throw "Audit failed: staff-only dashboard marker '$staffMarker' leaked into packaged Admin main.dart.js."
  }
}

if (Test-Path $zipPath) {
  Remove-Item -Force $zipPath
}
Compress-Archive -Path $packageDir -DestinationPath $zipPath -CompressionLevel Optimal

$zipInfo = Get-Item $zipPath
Write-Host "Packaged Admin web folder: $packageDir"
Write-Host ("Packaged Admin ZIP: {0} ({1:N2} MB)" -f $zipInfo.FullName, ($zipInfo.Length / 1MB))
Write-Host "Bundle hygiene audit: PASS (API_BASE_URL=$ApiBaseUrl, 0 forbidden files, 0 staff dashboard markers)"
