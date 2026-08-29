function Invoke-SyncXcodeCloudEnv {
  param(
    [Parameter(Mandatory)]$Config,
    [switch]$WhatIf
  )

  if (-not $Config.SyncXcodeCloudEnv) { return 0 }

  if ($Config.DartDefineKeys.Count -eq 0) {
    Write-Host 'No dartDefineKeys; skipping Xcode Cloud env sync.'
    return 0
  }

  foreach ($req in @('AscKeyId', 'AscIssuerId', 'AscKeyPath', 'XcodeCloudProductId', 'XcodeCloudWorkflowId')) {
    if (-not $Config.$req) { throw "SyncXcodeCloudEnv requires $req" }
  }

  $script = Join-Path $Config.TargetPath 'scripts/xcode_cloud/sync_env_vars.py'
  if (-not (Test-Path $script)) {
    throw "Missing $script — re-run with -IncludeXcodeCloud first"
  }

  if ($WhatIf) {
    Write-Host "Would sync $($Config.DartDefineKeys -join ', ') to ASC workflow $($Config.XcodeCloudWorkflowId)"
    return 0
  }

  $env:ASC_KEY_ID = $Config.AscKeyId
  $env:ASC_ISSUER_ID = $Config.AscIssuerId
  $env:ASC_KEY_PATH = $Config.AscKeyPath
  $env:XCODE_CLOUD_PRODUCT_ID = $Config.XcodeCloudProductId
  $env:XCODE_CLOUD_WORKFLOW_ID = $Config.XcodeCloudWorkflowId
  $env:XCODE_CLOUD_DART_DEFINE_KEYS = ($Config.DartDefineKeys -join ',')
  foreach ($k in $Config.DartDefineKeys) {
    Set-Item -Path "Env:$k" -Value ([string]$Config.DartDefineValues[$k])
  }

  py -3 $script
  if ($LASTEXITCODE -ne 0) {
    Write-Host 'Set variables manually: App Store Connect → Xcode Cloud → Workflow → Environment'
    Write-Host "See docs/xcode-cloud-operator-guide.md and $($Config.TargetPath)/docs/xcode-cloud-ios-release.md"
    throw "Xcode Cloud env sync failed (exit $LASTEXITCODE)"
  }

  return 0
}
