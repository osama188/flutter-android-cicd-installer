function Get-IosCrashlyticsUploadShellScriptLine {
  param([Parameter(Mandatory)][string]$InstallerRoot)

  $template = Join-Path $InstallerRoot `
    'templates/ios/xcode/crashlytics-upload.shellScript.pbxproj-line.txt'
  if (-not (Test-Path $template)) {
    throw "Missing Crashlytics shellScript template: $template"
  }
  return (Get-Content -Raw $template).Trim()
}

function Update-IosCrashlyticsScript {
  param(
    [Parameter(Mandatory)][string]$TargetPath,
    [Parameter(Mandatory)][string]$InstallerRoot,
    [switch]$WhatIf
  )

  $pbx = Join-Path $TargetPath 'ios/Runner.xcodeproj/project.pbxproj'
  if (-not (Test-Path $pbx)) {
    Write-Warning "iOS Xcode project not found; skipping Crashlytics script patch ($pbx)"
    return $null
  }

  $content = Get-Content -Raw $pbx
  if ($content -notmatch 'flutterfire upload-crashlytics-symbols') {
    Write-Host "Skip (no FlutterFire Crashlytics phase): $pbx"
    return $null
  }
  if ($content -match 'CI_XCODEBUILD_ACTION' -and $content -match 'SKIP_CRASHLYTICS_SYMBOL_UPLOAD') {
    Write-Host "Skip (Crashlytics Xcode Cloud guard already present): $pbx"
    return $pbx
  }

  $newAssign = Get-IosCrashlyticsUploadShellScriptLine -InstallerRoot $InstallerRoot
  if ($newAssign -notmatch '^shellScript = "') {
    throw 'Crashlytics template must be a full shellScript assignment line'
  }

  $lines = Get-Content $pbx
  $idx = -1
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ($line -match 'shellScript\s*=' -and (
        $line -match 'upload-crashlytics-symbols' -or
        $line -match 'FlutterFire Crashlytics' -or
        ($line -match 'shellScript\s*=' -and $i -gt 0 -and (
          ($lines[($i - 15)..($i - 1)] -join "`n") -match 'flutterfire upload-crashlytics-symbols'
        ))
      )) {
      $idx = $i
      break
    }
  }

  if ($idx -lt 0) {
    # Fallback: first shellScript line that mentions flutterfire upload path resolution
    for ($i = 0; $i -lt $lines.Count; $i++) {
      if ($lines[$i] -match 'shellScript\s*=' -and $lines[$i] -match 'FirebaseCrashlytics') {
        # Prefer the one near FlutterFire phase name
        $windowStart = [Math]::Max(0, $i - 20)
        $window = $lines[$windowStart..$i] -join "`n"
        if ($window -match 'FlutterFire') {
          $idx = $i
          break
        }
      }
    }
  }

  if ($idx -lt 0) {
    Write-Warning "FlutterFire Crashlytics phase found but shellScript line not located: $pbx"
    return $null
  }

  # Preserve leading whitespace from the existing line
  $indent = ''
  if ($lines[$idx] -match '^(\s*)') { $indent = $Matches[1] }
  $replacement = $indent + $newAssign

  if ($WhatIf) {
    Write-Host "Would patch Crashlytics upload shellScript at line $($idx + 1): $pbx"
    return $pbx
  }

  $lines[$idx] = $replacement
  [System.IO.File]::WriteAllLines($pbx, $lines)
  Write-Host "Patched Crashlytics SPM upload script: $pbx"
  return $pbx
}
