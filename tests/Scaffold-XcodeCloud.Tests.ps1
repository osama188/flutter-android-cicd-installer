. "$PSScriptRoot/../lib/Scaffold-Files.ps1"
. "$PSScriptRoot/../lib/Render-Template.ps1"
. "$PSScriptRoot/../lib/InstallConfig.ps1"

$InstallerRoot = (Resolve-Path "$PSScriptRoot/..").Path

function New-TestFlutterFixture {
  param([string]$Root)
  New-Item -ItemType Directory -Force -Path (Join-Path $Root 'ios/Runner.xcodeproj') | Out-Null
  Set-Content -Path (Join-Path $Root 'pubspec.yaml') -Value 'name: test_app'
  Set-Content -Path (Join-Path $Root 'ios/Runner.xcodeproj/project.pbxproj') -Value 'shellScript = "test";'
}

Describe 'Invoke-ScaffoldXcodeCloudFiles' {
  It 'writes ci_scripts and runbook under WhatIf' {
    $root = Join-Path $TestDrive 'xc-whatif'
    New-TestFlutterFixture -Root $root
    $cfg = New-InstallConfig `
      -TargetPath $root `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -IncludeXcodeCloud $true `
      -DartDefineKeys @('API_URL')
    $written = Invoke-ScaffoldXcodeCloudFiles -Config $cfg -InstallerRoot $InstallerRoot -Force -WhatIf
    ($written -join "`n") | Should Match 'ci_post_clone'
    ($written -join "`n") | Should Match 'ci_pre_xcodebuild'
    ($written -join "`n") | Should Match 'xcode-cloud-ios-release'
    ($written -join "`n") | Should Match 'xcode_cloud'
  }

  It 'returns empty when IncludeXcodeCloud is false' {
    $root = Join-Path $TestDrive 'xc-skip'
    New-TestFlutterFixture -Root $root
    $cfg = New-InstallConfig `
      -TargetPath $root `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -IncludeXcodeCloud $false
    $result = Invoke-ScaffoldXcodeCloudFiles -Config $cfg -InstallerRoot $InstallerRoot -Force
    @($result).Count | Should Be 0
  }

  It 'renders ci_pre_xcodebuild with two keys containing API_URL' {
    $root = Join-Path $TestDrive 'xc-two-keys'
    New-TestFlutterFixture -Root $root
    $cfg = New-InstallConfig `
      -TargetPath $root `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -IncludeXcodeCloud $true `
      -DartDefineKeys @('API_URL', 'API_KEY')
    Invoke-ScaffoldXcodeCloudFiles -Config $cfg -InstallerRoot $InstallerRoot -Force | Out-Null
    $script = Get-Content -Raw (Join-Path $root 'ios/ci_scripts/ci_pre_xcodebuild.sh')
    $script | Should Match 'API_URL'
    $script | Should Match 'API_KEY'
    $script | Should Match 'dart-define-from-file'
    $script -notmatch "`r" | Should Be $true
  }

  It 'renders ci_pre_xcodebuild without keys and does not contain SUPABASE' {
    $root = Join-Path $TestDrive 'xc-no-keys'
    New-TestFlutterFixture -Root $root
    $cfg = New-InstallConfig `
      -TargetPath $root `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -Platform Android `
      -IncludeXcodeCloud $true `
      -DartDefineKeys @()
    Invoke-ScaffoldXcodeCloudFiles -Config $cfg -InstallerRoot $InstallerRoot -Force | Out-Null
    $script = Get-Content -Raw (Join-Path $root 'ios/ci_scripts/ci_pre_xcodebuild.sh')
    $script | Should Not Match 'SUPABASE'
    $script | Should Match "echo '\{\}' > dart_defines.json"
    $script | Should Match 'dart-define-from-file'
    $script | Should Match "DART_DEFINES='"
    $script | Should Not Match 'DART_DEFINES=\.'
    $script -notmatch "`r" | Should Be $true
    $doc = Get-Content -Raw (Join-Path $root 'docs/xcode-cloud-ios-release.md')
    $doc | Should Match '_None required_'
    $doc | Should Match 'empty `dart_defines.json`'
  }
}

Describe 'Invoke-ScaffoldFiles Xcode Cloud wiring' {
  It 'scaffolds Xcode Cloud when Platform is Android-only' {
    $root = Join-Path $TestDrive 'xc-android-only'
    New-TestFlutterFixture -Root $root
    $cfg = New-InstallConfig `
      -TargetPath $root `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -Platform Android `
      -IncludeXcodeCloud $true `
      -DartDefineKeys @('API_URL')
    $written = Invoke-ScaffoldFiles -Config $cfg -InstallerRoot $InstallerRoot -Force -WhatIf
    ($written -join "`n") | Should Match 'ci_post_clone'
    ($written -join "`n") | Should Not Match 'deploy-ios.yml'
  }
}
