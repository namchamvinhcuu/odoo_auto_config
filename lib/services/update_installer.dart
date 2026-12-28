import 'dart:io';

import 'package:path/path.dart' as p;

/// Starts the script that replaces the app once all its windows are closed.
///
/// The scripts take every path as an argument or from the environment, never as
/// script text: a quote or a `$` in a folder name must not become code.
///
/// `detached` also closes the files this app has open. A script that kept them
/// would hand them to the new app, and the old AppImage would stay mounted.
class UpdateInstaller {
  /// How long a script waits for the windows to close. A wrong process id in the
  /// registry must not block updates for good, and renaming the app is safe while
  /// an old window still runs.
  static const _waitLimit = Duration(seconds: 20);

  static String get _logPath => p.join(
        Platform.environment['HOME'] ??
            Platform.environment['USERPROFILE'] ??
            Directory.systemTemp.path,
        '.config',
        'odoo_auto_config',
        'update.log',
      );

  /// Replace [target] by [newApp] (both on one disk), remove [staging] and start
  /// the app again. macOS and Linux.
  static Future<void> startUnix({
    required String newApp,
    required String target,
    required String staging,
    required Iterable<int> pids,
    Duration waitLimit = _waitLimit,
  }) async {
    await Process.start(
      '/bin/bash',
      [
        '-c',
        unixScript,
        'wsc_update',
        newApp,
        target,
        staging,
        _logPath,
        '${waitLimit.inSeconds}',
        for (final pid in pids) '$pid',
      ],
      runInShell: false,
      mode: ProcessStartMode.detached,
    );
  }

  /// The same for Windows. An empty [target] means that [newApp] is an MSIX
  /// package, which Windows installs itself.
  static Future<void> startWindows({
    required String newApp,
    required String target,
    required String staging,
    required Iterable<int> pids,
  }) async {
    // Not in [staging]: cmd.exe keeps this folder open while the script runs.
    final folder = await Directory.systemTemp.createTemp('wsc-update-script-');
    await File(p.join(folder.path, 'update.ps1'))
        .writeAsString(target.isEmpty ? msixScript : portableScript);
    // Through cmd.exe: a detached process has no console, and powershell.exe cannot
    // start without one. Started by cmd.exe it gets its own. The paths go through
    // the environment, because cmd.exe would read a `&` in them as code.
    await Process.start(
      'powershell.exe',
      [
        '-WindowStyle', 'Hidden', //
        '-ExecutionPolicy', 'Bypass',
        '-File', 'update.ps1',
      ],
      workingDirectory: folder.path,
      environment: {
        'WSC_NEW': newApp,
        'WSC_TARGET': target,
        'WSC_STAGING': staging,
        'WSC_LOG': _logPath,
        'WSC_LIMIT': '${_waitLimit.inSeconds}',
        'WSC_PIDS': pids.join(' '),
      },
      runInShell: true,
      mode: ProcessStartMode.detached,
    );
  }

  static const unixScript = r'''
new=$1 target=$2 staging=$3 log=$4 limit=$5
shift 5
{ : > "$log"; } 2>/dev/null && exec > "$log" 2>&1
cd /

echo "Waiting for: $*"
for pid in "$@"; do
  while kill -0 "$pid" 2>/dev/null; do
    if [ "$SECONDS" -ge "$limit" ]; then
      echo "$pid still runs, going on"
      break
    fi
    sleep 0.2
  done
done

app=$target
if [ -d "$target" ]; then
  # A folder (macOS) cannot be replaced in one step.
  # .app at the end: the user can still open it if everything below fails.
  old="${target%.app}.old-$$.app"
  if mv "$target" "$old"; then
    if mv "$new" "$target"; then
      rm -rf "$old"
      echo "Updated $target"
    else
      echo "Cannot put the new version in place, taking the old one back"
      mv "$old" "$target" || app=$old
    fi
  fi
elif mv -f "$new" "$target"; then
  echo "Updated $target"
fi
rm -rf "$staging"

echo "Starting $app"
if [ "$(uname)" = Darwin ]; then
  # -n: an old window may still run.
  exec open -n "$app"
fi
exec "$app" > /dev/null 2>&1
''';

  static const _windowsStart = r'''
$ErrorActionPreference = 'Stop'
$New = $env:WSC_NEW
$Target = $env:WSC_TARGET
$Staging = $env:WSC_STAGING
try { Start-Transcript -Path $env:WSC_LOG -Force | Out-Null } catch { }

Write-Host "Waiting for: $env:WSC_PIDS"
$until = (Get-Date).AddSeconds([int]$env:WSC_LIMIT)
foreach ($id in -split $env:WSC_PIDS) {
  while ((Get-Process -Id $id -ErrorAction SilentlyContinue) -and ((Get-Date) -lt $until)) {
    Start-Sleep -Milliseconds 300
  }
}
''';

  static const _windowsEnd = r'''
try { Stop-Transcript | Out-Null } catch { }
Remove-Item -LiteralPath $Staging -Recurse -Force -ErrorAction SilentlyContinue
Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
''';

  static const portableScript = '$_windowsStart'
      r'''
$old = "$Target.old-$PID.exe"
try {
  Move-Item -LiteralPath $Target -Destination $old
  try {
    Move-Item -LiteralPath $New -Destination $Target
  } catch {
    Move-Item -LiteralPath $old -Destination $Target
    throw
  }
  Remove-Item -LiteralPath $old -Force -ErrorAction SilentlyContinue
  # Not started: SmartScreen stops a new .exe that nobody opened by hand.
  Write-Host "Updated $Target"
} catch {
  Write-Host "Update failed: $_"
  $app = if (Test-Path -LiteralPath $Target) { $Target } else { $old }
  Start-Process -FilePath $app
}
'''
      '$_windowsEnd';

  static const msixScript = '$_windowsStart'
      r'''
try {
  Add-AppPackage -Path $New -ForceApplicationShutdown -ForceUpdateFromAnyVersion
  Write-Host "Updated"
} catch {
  Write-Host "Update failed: $_"
}
Start-Sleep -Seconds 1

# The .exe itself: shell:AppsFolder does not work without a desktop shell. After a
# failure this is the old version, which is still installed.
$app = Get-AppxPackage | Where-Object { $_.Name -like '*odoo*auto*config*' } | Select-Object -First 1
if ($app) {
  $exe = Get-ChildItem (Join-Path $app.InstallLocation '*.exe') -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($exe) { Start-Process -FilePath $exe.FullName } else { Write-Host 'No .exe in the package' }
} else {
  Write-Host 'Package not found'
}
'''
      '$_windowsEnd';
}
