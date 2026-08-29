. "$PSScriptRoot/../lib/InstallConfig.ps1"
. "$PSScriptRoot/../lib/Sync-XcodeCloudEnv.ps1"

Describe 'Invoke-SyncXcodeCloudEnv' {
  It 'returns 0 when SyncXcodeCloudEnv is false' {
    $cfg = New-InstallConfig `
      -TargetPath $TestDrive `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -SyncXcodeCloudEnv $false
    Invoke-SyncXcodeCloudEnv -Config $cfg | Should Be 0
  }

  It 'WhatIf prints would-sync message without calling ASC' {
    $root = Join-Path $TestDrive 'sync-whatif'
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'scripts/xcode_cloud') | Out-Null
    Set-Content -Path (Join-Path $root 'scripts/xcode_cloud/sync_env_vars.py') -Value 'print("sync")'
    $cfg = New-InstallConfig `
      -TargetPath $root `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -SyncXcodeCloudEnv $true `
      -IncludeXcodeCloud $true `
      -DartDefineKeys @('API_URL') `
      -AscKeyId 'KEY' `
      -AscIssuerId 'ISSUER' `
      -AscKeyPath 'C:\keys\AuthKey.p8' `
      -XcodeCloudProductId 'prod-1' `
      -XcodeCloudWorkflowId 'wf-1'
    $out = Invoke-SyncXcodeCloudEnv -Config $cfg -WhatIf 6>&1 | Out-String
    $out | Should Match 'Would sync'
    $out | Should Match 'API_URL'
  }

  It 'skips sync when no dartDefineKeys' {
    $cfg = New-InstallConfig `
      -TargetPath $TestDrive `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -SyncXcodeCloudEnv $true `
      -DartDefineKeys @()
    Invoke-SyncXcodeCloudEnv -Config $cfg | Should Be 0
  }

  It 'throws when required ASC fields missing' {
    $root = Join-Path $TestDrive 'sync-missing'
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'scripts/xcode_cloud') | Out-Null
    Set-Content -Path (Join-Path $root 'scripts/xcode_cloud/sync_env_vars.py') -Value 'print("sync")'
    $cfg = New-InstallConfig `
      -TargetPath $root `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -SyncXcodeCloudEnv $true `
      -DartDefineKeys @('API_URL')
    { Invoke-SyncXcodeCloudEnv -Config $cfg } | Should Throw 'SyncXcodeCloudEnv requires AscKeyId'
  }
}
