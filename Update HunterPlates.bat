@echo off
rem Update HunterPlates: double-click to install the HunterPlates addon into
rem WoW: Forever and keep it up to date (checked at every Windows sign-in).
rem   "Update HunterPlates.bat" remove   turns the automatic updates off again
rem   "Update HunterPlates.bat" find     shows which AddOns folder it would use
setlocal
title HunterPlates updater
set "HP_SELF=%~f0"
set "HP_MODE=Install"
if /i "%~1"=="remove" set "HP_MODE=Remove"
if /i "%~1"=="find" set "HP_MODE=Find"
set "HP_DIR=%LOCALAPPDATA%\HunterPlatesUpdater"
if not exist "%HP_DIR%" mkdir "%HP_DIR%"
powershell -NoProfile -Command "$s=[IO.File]::ReadAllText($env:HP_SELF); $m='##'+'POWERSHELL'+'##'; $i=$s.IndexOf($m); if($i -lt 0){exit 2}; [IO.File]::WriteAllText((Join-Path $env:HP_DIR 'update.ps1'), $s.Substring($i+$m.Length).TrimStart(), (New-Object Text.UTF8Encoding $true))"
if errorlevel 1 goto failed
powershell -NoProfile -ExecutionPolicy RemoteSigned -File "%HP_DIR%\update.ps1" -Mode %HP_MODE%
goto done
:failed
echo Could not set up the updater. Send a screenshot of this window to whoever gave you HunterPlates.
:done
if not defined HP_NOPAUSE pause
exit /b
##POWERSHELL##
# HunterPlates updater. Written by "Update HunterPlates.bat" to
# %LOCALAPPDATA%\HunterPlatesUpdater\update.ps1 and run from there.
# It downloads the latest HunterPlates from GitHub and copies the addon's
# files (.toc .lua .xml .md .txt) into WoW: Forever's AddOns folder.
# It never runs anything it downloads.
#   -Mode Install  double-click: update now, then at every Windows sign-in
#   -Mode Auto     at Windows sign-in (Startup folder shortcut): update quietly
#   -Mode Remove   turn the automatic updates off; HunterPlates stays installed
#   -Mode Find     list the WoW: Forever AddOns folders found on this PC
param(
  [ValidateSet('Install', 'Auto', 'Remove', 'Find')] [string]$Mode = 'Auto',
  [string]$ZipFile = '',       # tests: a local zip instead of the download
  [string]$AddOnsFolder = '',  # tests: this AddOns folder instead of searching
  [string]$StateDir = '',      # tests: instead of %LOCALAPPDATA%\HunterPlatesUpdater
  [string]$StartupDir = ''     # tests: instead of the Windows Startup folder
)

$Repo = 'Schio248/HunterPlates'
$ZipUrl = "https://github.com/$Repo/archive/refs/heads/main.zip"
$Addon = 'HunterPlates'
$AddonTypes = @('.toc', '.lua', '.xml', '.md', '.txt')

if (-not $StateDir) { $StateDir = Join-Path $env:LOCALAPPDATA 'HunterPlatesUpdater' }
if (-not $StartupDir) { $StartupDir = [Environment]::GetFolderPath('Startup') }
$Log = Join-Path $StateDir 'log.txt'
$Remembered = Join-Path $StateDir 'addons-folder.txt'
$Shortcut = Join-Path $StartupDir 'HunterPlates Updater.lnk'
$Loud = $Mode -ne 'Auto'
New-Item -ItemType Directory -Path $StateDir -Force | Out-Null

function Say([string]$text) {
  if ($Loud) { Write-Host $text }
  try {
    if ((Test-Path -LiteralPath $Log) -and (Get-Item -LiteralPath $Log).Length -gt 200KB) { Remove-Item -LiteralPath $Log -Force }
    Add-Content -LiteralPath $Log -Value ('{0:yyyy-MM-dd HH:mm:ss}  {1}' -f (Get-Date), $text)
  } catch { }
}

# AddOns folders of every WoW: Forever install found on this PC, existing ones first.
function Find-AddOnsFolders {
  $roots = New-Object System.Collections.Generic.List[string]
  # 1. Windows' list of installed programs
  foreach ($key in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
                   'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
                   'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*') {
    foreach ($e in @(Get-ItemProperty -Path $key -ErrorAction SilentlyContinue)) {
      if ("$($e.DisplayName)" -like 'World of Warcraft*' -and $e.InstallLocation) { $roots.Add([string]$e.InstallLocation) }
    }
  }
  # 2. Battle.net's own list of installed games
  $db = Join-Path $env:ProgramData 'Battle.net\Agent\product.db'
  if (Test-Path -LiteralPath $db) {
    try {
      $text = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($db))
      foreach ($m in [regex]::Matches($text, '[A-Za-z]:[/\\][^\x00-\x1f"<>|*?]{0,200}?World of Warcraft')) { $roots.Add($m.Value) }
    } catch { }
  }
  # 3. the usual places on every drive
  foreach ($d in [IO.DriveInfo]::GetDrives()) {
    if ($d.DriveType -ne 'Fixed' -or -not $d.IsReady) { continue }
    foreach ($sub in 'Program Files (x86)\World of Warcraft', 'Program Files\World of Warcraft',
                     'Program Files (x86)\Battle.net\World of Warcraft', 'Program Files\Battle.net\World of Warcraft',
                     'World of Warcraft', 'Games\World of Warcraft', 'Battle.net\World of Warcraft', 'Blizzard\World of Warcraft') {
      $roots.Add((Join-Path $d.RootDirectory.FullName $sub))
    }
  }
  $found = New-Object System.Collections.Generic.List[string]
  foreach ($r in $roots) {
    $r = ($r -replace '/', '\').TrimEnd('\')
    if (-not $r) { continue }
    foreach ($base in @($r, (Split-Path -Parent $r))) {
      if (-not $base) { continue }
      $forever = Join-Path $base '_forever_'
      if (Test-Path -LiteralPath $forever -PathType Container) {
        $a = Join-Path $forever 'Interface\AddOns'
        if (-not ($found -contains $a)) { $found.Add($a) }
      }
    }
  }
  $have = @($found | Where-Object { Test-Path -LiteralPath $_ })
  $rest = @($found | Where-Object { -not (Test-Path -LiteralPath $_) })
  return @($have + $rest)
}

function Ask-ForFolder {
  Write-Host 'WoW: Forever was not found by itself. Pick your "World of Warcraft" folder in the window that opens.'
  Add-Type -AssemblyName System.Windows.Forms
  $owner = New-Object System.Windows.Forms.Form
  $owner.TopMost = $true
  $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
  $dlg.Description = 'Pick your World of Warcraft folder (the one that holds _forever_)'
  if ($dlg.ShowDialog($owner) -ne [System.Windows.Forms.DialogResult]::OK) { return $null }
  $p = $dlg.SelectedPath.TrimEnd('\')
  $leaf = Split-Path -Leaf $p
  if (Test-Path -LiteralPath (Join-Path $p '_forever_')) { return (Join-Path $p '_forever_\Interface\AddOns') }
  if ($leaf -eq '_forever_') { return (Join-Path $p 'Interface\AddOns') }
  if ($leaf -eq 'Interface') { return (Join-Path $p 'AddOns') }
  if ($leaf -eq 'AddOns') { return $p }
  Write-Host 'That folder has no _forever_ folder in it.'
  return $null
}

function Get-AddOnsFolder {
  if ($AddOnsFolder) { return $AddOnsFolder }
  if (Test-Path -LiteralPath $Remembered) {
    $p = "$(Get-Content -LiteralPath $Remembered -Raw)".Trim()
    if ($p -and (Test-Path -LiteralPath (Split-Path -Parent (Split-Path -Parent $p)))) { return $p }
  }
  $all = @(Find-AddOnsFolders)
  $pick = $null
  if ($all.Count -gt 0) { $pick = $all[0] } elseif ($Loud) { $pick = Ask-ForFolder }
  if ($pick) { Set-Content -LiteralPath $Remembered -Value $pick }
  return $pick
}

function Test-Same($files, [string]$dest) {
  if (-not (Test-Path -LiteralPath $dest)) { return $false }
  $have = @(Get-ChildItem -LiteralPath $dest -File)
  if ($have.Count -ne $files.Count) { return $false }
  foreach ($f in $files) {
    $o = Join-Path $dest $f.Name
    if (-not (Test-Path -LiteralPath $o)) { return $false }
    if ((Get-FileHash -LiteralPath $o -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash) { return $false }
  }
  return $true
}

function Update-Addon([string]$addons) {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
  $work = Join-Path ([IO.Path]::GetTempPath()) ('HunterPlates-update-' + [guid]::NewGuid().ToString('N'))
  New-Item -ItemType Directory -Path $work | Out-Null
  try {
    $zip = Join-Path $work 'latest.zip'
    if ($ZipFile) {
      Copy-Item -LiteralPath $ZipFile -Destination $zip
    } else {
      $ProgressPreference = 'SilentlyContinue'
      Invoke-WebRequest -Uri $ZipUrl -OutFile $zip -UseBasicParsing -TimeoutSec 60
    }
    $unpacked = Join-Path $work 'files'
    Expand-Archive -LiteralPath $zip -DestinationPath $unpacked
    $toc = Get-ChildItem -LiteralPath $unpacked -Recurse -File -Filter "$Addon.toc" |
      Where-Object { $_.Directory.Name -eq $Addon } | Select-Object -First 1
    if (-not $toc) { throw "the download has no $Addon folder" }
    $files = @(Get-ChildItem -LiteralPath $toc.DirectoryName -File | Where-Object { $AddonTypes -contains $_.Extension.ToLower() })
    $version = '?'
    $v = Select-String -LiteralPath $toc.FullName -Pattern '^## Version:\s*(\S+)' | Select-Object -First 1
    if ($v) { $version = $v.Matches[0].Groups[1].Value }
    $dest = Join-Path $addons $Addon
    if (Test-Same $files $dest) { Say "HunterPlates $version is up to date."; return }
    New-Item -ItemType Directory -Path $dest -Force | Out-Null
    foreach ($f in $files) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $dest $f.Name) -Force }
    $names = @($files | ForEach-Object { $_.Name })
    foreach ($o in @(Get-ChildItem -LiteralPath $dest -File)) {
      if (-not ($names -contains $o.Name)) { Remove-Item -LiteralPath $o.FullName -Force }
    }
    Say "Installed HunterPlates $version."
  } finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
  }
}

function Set-AutoStart {
  $ps = Join-Path $PSHOME 'powershell.exe'
  $script = Join-Path $StateDir 'update.ps1'
  New-Item -ItemType Directory -Path $StartupDir -Force | Out-Null
  $sh = (New-Object -ComObject WScript.Shell).CreateShortcut($Shortcut)
  $sh.TargetPath = $ps
  $sh.Arguments = "-NoProfile -ExecutionPolicy RemoteSigned -File `"$script`" -Mode Auto"
  $sh.WindowStyle = 7
  $sh.Description = 'Keeps the HunterPlates addon up to date'
  $sh.Save()
}

try {
  if ($Mode -eq 'Remove') {
    if (Test-Path -LiteralPath $Shortcut) { Remove-Item -LiteralPath $Shortcut -Force }
    Say 'Automatic updates are off. HunterPlates itself stays installed.'
    exit 0
  }
  if ($Mode -eq 'Find') {
    $all = @(Find-AddOnsFolders)
    if ($all.Count -eq 0) { Write-Host 'No WoW: Forever found.' }
    foreach ($a in $all) { Write-Host "found: $a" }
    if (Test-Path -LiteralPath $Remembered) { Write-Host "in use: $("$(Get-Content -LiteralPath $Remembered -Raw)".Trim())" }
    exit 0
  }
  if ($Loud) { Write-Host 'HunterPlates updater'; Write-Host '' }
  $addons = Get-AddOnsFolder
  if (-not $addons) { Say 'No WoW: Forever folder found. Nothing was installed.'; exit 1 }
  if ($Loud) { Say "WoW: Forever AddOns folder: $addons" }
  Update-Addon $addons
  if ($Mode -eq 'Install') {
    Set-AutoStart
    Say 'Automatic updates are on: HunterPlates is checked every time you sign in to Windows.'
    Write-Host 'In the game, type /reload (or log in again) to load a new version.'
    Write-Host ''
  }
  exit 0
} catch {
  $msg = $_.Exception.Message
  if ($_.Exception -is [UnauthorizedAccessException] -or $msg -match 'denied') {
    $msg += ' Windows did not allow writing there: right-click "Update HunterPlates" and choose "Run as administrator".'
  }
  Say "Update failed: $msg"
  if ($Loud) { Write-Host 'Send a screenshot of this window to whoever gave you HunterPlates.' }
  exit 1
}
