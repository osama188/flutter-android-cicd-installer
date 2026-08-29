. "$PSScriptRoot/../lib/Update-IosCrashlyticsScript.ps1"

$InstallerRoot = (Resolve-Path "$PSScriptRoot/..").Path

Describe 'Update-IosCrashlyticsScript' {
  It 'patches FlutterFire shellScript when phase exists without fix' {
    $root = Join-Path $TestDrive 'proj'
    $proj = Join-Path $root 'ios/Runner.xcodeproj'
    New-Item -ItemType Directory -Force -Path $proj | Out-Null
    $pbx = Join-Path $proj 'project.pbxproj'
    $old = @'
/* Begin PBXShellScriptBuildPhase section */
		AAAA /* FlutterFire: "flutterfire upload-crashlytics-symbols" */ = {
			isa = PBXShellScriptBuildPhase;
			name = "FlutterFire: \"flutterfire upload-crashlytics-symbols\"";
			shellPath = /bin/sh;
			shellScript = "\n#!/bin/bash\nPATH=\"${PATH}:$FLUTTER_ROOT/bin\"\nDERIVED_DATA_PATH=$(echo \"$BUILD_ROOT\" | sed -E 's|(.*DerivedData/[^/]+).*|\\1|')\nPATH_TO_CRASHLYTICS_UPLOAD_SCRIPT=\"${DERIVED_DATA_PATH}/SourcePackages/checkouts/firebase-ios-sdk/Crashlytics/run\"\nflutterfire upload-crashlytics-symbols --upload-symbols-script-path=\"$PATH_TO_CRASHLYTICS_UPLOAD_SCRIPT\" --platform=ios --default-config=default\n";
		};
/* End PBXShellScriptBuildPhase section */
'@
    Set-Content -Path $pbx -Value $old -NoNewline

    Update-IosCrashlyticsScript -TargetPath $root -InstallerRoot $InstallerRoot |
      Should Not BeNullOrEmpty
    $patched = Get-Content -Raw $pbx
    $patched | Should Match 'SKIP_CRASHLYTICS_SYMBOL_UPLOAD'
    $patched | Should Match 'Crashlytics upload symbols script not found'
  }

  It 'is idempotent when fix already present' {
    $root = Join-Path $TestDrive 'proj2'
    $proj = Join-Path $root 'ios/Runner.xcodeproj'
    New-Item -ItemType Directory -Force -Path $proj | Out-Null
    $pbx = Join-Path $proj 'project.pbxproj'
    $line = Get-IosCrashlyticsUploadShellScriptLine -InstallerRoot $InstallerRoot
    $content = @"
		AAAA /* FlutterFire: `"flutterfire upload-crashlytics-symbols`" */ = {
			$name = `"FlutterFire: \`"flutterfire upload-crashlytics-symbols\`"`";
			$line
		};
"@
    # Use simple already-patched marker content
    Set-Content -Path $pbx -Value "flutterfire upload-crashlytics-symbols`nCI_XCODEBUILD_ACTION`nSKIP_CRASHLYTICS_SYMBOL_UPLOAD`nshellScript = `"old`";" -NoNewline
    $before = Get-Content -Raw $pbx
    Update-IosCrashlyticsScript -TargetPath $root -InstallerRoot $InstallerRoot | Out-Null
    $after = Get-Content -Raw $pbx
    $after | Should Be $before
  }

  It 'skips when no FlutterFire Crashlytics phase' {
    $root = Join-Path $TestDrive 'proj3'
    $proj = Join-Path $root 'ios/Runner.xcodeproj'
    New-Item -ItemType Directory -Force -Path $proj | Out-Null
    $pbx = Join-Path $proj 'project.pbxproj'
    Set-Content -Path $pbx -Value 'shellScript = "/bin/sh build";' -NoNewline
    Update-IosCrashlyticsScript -TargetPath $root -InstallerRoot $InstallerRoot |
      Should BeNullOrEmpty
  }

  It 'Crashlytics template places CI_XCODEBUILD_ACTION before PUB_CACHE' {
    $line = Get-IosCrashlyticsUploadShellScriptLine -InstallerRoot $InstallerRoot
    # Decode JSON string after shellScript =
    $json = ($line -replace '^shellScript = ','').TrimEnd(';')
    $script = $json | ConvertFrom-Json
    $guard = $script.IndexOf('CI_XCODEBUILD_ACTION')
    $pub = $script.IndexOf('${PUB_CACHE')
    $guard | Should BeGreaterThan -1
    $pub | Should BeGreaterThan -1
    $guard | Should BeLessThan $pub
  }

  It 'upgrades SKIP-only script to add CI_XCODEBUILD_ACTION guard' {
    $root = Join-Path $TestDrive 'proj-xc'
    $proj = Join-Path $root 'ios/Runner.xcodeproj'
    New-Item -ItemType Directory -Force -Path $proj | Out-Null
    $pbx = Join-Path $proj 'project.pbxproj'
    $old = @'
/* Begin PBXShellScriptBuildPhase section */
		AAAA /* FlutterFire: "flutterfire upload-crashlytics-symbols" */ = {
			isa = PBXShellScriptBuildPhase;
			name = "FlutterFire: \"flutterfire upload-crashlytics-symbols\"";
			shellPath = /bin/sh;
			shellScript = "\n#!/bin/bash\nset -euo pipefail\nPATH=\"${PATH}:$FLUTTER_ROOT/bin:${PUB_CACHE}/bin\"\nif [ \"${SKIP_CRASHLYTICS_SYMBOL_UPLOAD:-0}\" = \"1\" ]; then\n  exit 0\nfi\nflutterfire upload-crashlytics-symbols --default-config=default\n";
		};
/* End PBXShellScriptBuildPhase section */
'@
    Set-Content -Path $pbx -Value $old -NoNewline
    Update-IosCrashlyticsScript -TargetPath $root -InstallerRoot $InstallerRoot | Should Not BeNullOrEmpty
    $patched = Get-Content -Raw $pbx
    $patched | Should Match 'CI_XCODEBUILD_ACTION'
  }
}
