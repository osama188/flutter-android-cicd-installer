function New-InstallConfig {
  param(
    [Parameter(Mandatory)][string]$TargetPath,
    [Parameter(Mandatory)][string]$PackageName,
    [Parameter(Mandatory)][string]$FlutterVersion,
    [Parameter(Mandatory)][string]$GitHubEnvironment,
    [Parameter(Mandatory)][string]$PlayStoreTrack,
    [Parameter(Mandatory)][string]$GitHubRepo,
    [ValidateSet('Android', 'iOS', 'Both')]
    [string]$Platform = 'Both',
    [string[]]$DartDefineKeys = @(),
    [string]$BundleId = '',
    [string]$MatchGitUrl = '',
    [string]$KeystorePath = '',
    [string]$KeyAlias = '',
    [string]$KeyPassword = '',
    [string]$StorePassword = '',
    [string]$ServiceAccountJsonPath = '',
    [string]$AscKeyId = '',
    [string]$AscIssuerId = '',
    [string]$AscKeyPath = '',
    [string]$MatchPassword = '',
    [string]$MatchGitUsername = '',
    [string]$MatchGitPat = '',
    [bool]$InHouse = $false,
    [hashtable]$DartDefineValues = @{},
    [bool]$IncludeXcodeCloud = $false,
    [bool]$SyncXcodeCloudEnv = $false,
    [string]$XcodeCloudProductId = '',
    [string]$XcodeCloudWorkflowId = ''
  )

  [PSCustomObject]@{
    TargetPath             = (Resolve-Path $TargetPath).Path
    PackageName            = $PackageName
    BundleId               = $(if ($BundleId) { $BundleId } else { $PackageName })
    FlutterVersion         = $FlutterVersion
    GitHubEnvironment      = $GitHubEnvironment
    PlayStoreTrack         = $PlayStoreTrack
    GitHubRepo             = $GitHubRepo
    Platform               = $Platform
    DartDefineKeys         = @($DartDefineKeys)
    MatchGitUrl            = $MatchGitUrl
    KeystorePath           = $KeystorePath
    KeyAlias               = $KeyAlias
    KeyPassword            = $KeyPassword
    StorePassword          = $StorePassword
    ServiceAccountJsonPath = $ServiceAccountJsonPath
    AscKeyId               = $AscKeyId
    AscIssuerId            = $AscIssuerId
    AscKeyPath             = $AscKeyPath
    MatchPassword          = $MatchPassword
    MatchGitUsername       = $MatchGitUsername
    MatchGitPat            = $MatchGitPat
    InHouse                = $InHouse
    DartDefineValues       = $DartDefineValues
    IncludeXcodeCloud      = $IncludeXcodeCloud
    SyncXcodeCloudEnv      = $SyncXcodeCloudEnv
    XcodeCloudProductId    = $XcodeCloudProductId
    XcodeCloudWorkflowId   = $XcodeCloudWorkflowId
  }
}

function Get-XcodeCloudDartDefinesShellBlocks {
  param([string[]]$Keys = @())

  # Always pass --dart-define-from-file so XC matches Fastlane's optional
  # dart_defines.json path (dancing_cactus / no-secret apps write "{}").
  $defineFlags = " \`n  --dart-define-from-file=dart_defines.json"

  if (-not $Keys -or $Keys.Count -eq 0) {
    return @{
      EnvFailFast        = ''
      JqBlock            = @"
# No required compile-time secrets. Empty object keeps the Flutter define
# pipeline consistent with Fastlane's optional dart_defines.json.
echo '{}' > dart_defines.json
"@
      FlutterDefineFlags = $defineFlags
      AssertDartDefines  = @"
GENERATED_XCCONFIG="ios/Flutter/Generated.xcconfig"
if ! grep -q 'DART_DEFINES=' "`${GENERATED_XCCONFIG}"; then
  echo "DART_DEFINES missing from `${GENERATED_XCCONFIG}."
  exit 1
fi
"@
    }
  }
  $checks = ($Keys | ForEach-Object {
    "if [ -z `"`${$_}:-}`" ]; then`n  echo `"$_ must be set in the Xcode Cloud workflow environment.`"`n  exit 1`nfi"
  }) -join "`n"
  $argLines = ($Keys | ForEach-Object { "  --arg $_ `"`${$_}`" \" }) -join "`n"
  $jsonInner = ($Keys | ForEach-Object { "${_}: `$$_" }) -join ', '
  $jq = @"
jq -n \
$argLines
  '{$jsonInner}' \
  > dart_defines.json
"@
  return @{
    EnvFailFast        = $checks
    JqBlock            = $jq
    FlutterDefineFlags = $defineFlags
    AssertDartDefines  = @"
GENERATED_XCCONFIG="ios/Flutter/Generated.xcconfig"
if ! grep -q 'DART_DEFINES=.' "`${GENERATED_XCCONFIG}"; then
  echo "DART_DEFINES missing from `${GENERATED_XCCONFIG}."
  exit 1
fi
"@
  }
}

function Get-DartDefinesWorkflowBlocks {
  param([string[]]$Keys)

  if ($Keys.Count -eq 0) {
    return @{
      DartDefinesStep  = ''
      TestCommand      = 'flutter test'
      BuildDefineFlags = ''
    }
  }

  $envBlock = ($Keys | ForEach-Object {
    "          $_`: `${{ secrets.$_ }}"
  }) -join "`n"

  $argLines = [System.Collections.Generic.List[string]]::new()
  $jsonPairs = [System.Collections.Generic.List[string]]::new()
  foreach ($key in $Keys) {
    $argLines.Add("            --arg $key ""`${$key}"" \")
    $jsonPairs.Add(('{0}: {1}' -f $key, ('$' + $key)))
  }

  $jsonFilter = "'{$($jsonPairs -join ', ')}' \"

  $dartStep = @(
    '      - name: Create dart_defines.json'
    '        env:'
    $envBlock
    '        run: |'
    '          jq -n \'
    $argLines
    "            $jsonFilter"
    '            > dart_defines.json'
  ) -join "`n"

  return @{
    DartDefinesStep  = $dartStep
    TestCommand      = 'flutter test --dart-define-from-file=dart_defines.json'
    BuildDefineFlags = " \`n            --dart-define-from-file=dart_defines.json"
  }
}

function Get-IosDartDefinesWorkflowBlocks {
  param([string[]]$Keys)

  if ($Keys.Count -eq 0) {
    return @{
      DartDefinesStep = ''
    }
  }

  $dart = Get-DartDefinesWorkflowBlocks -Keys $Keys
  $validationLines = ($Keys | ForEach-Object {
    '          if [ -z "${{{0}:-}}" ]; then echo "Secret {0} is empty"; exit 1; fi' -f $_
  }) -join "`n"

  $dartStep = $dart.DartDefinesStep -replace (
    '(        run: \|)\r?\n'
  ), "`$1`n          set -euo pipefail`n$validationLines`n"

  return @{
    DartDefinesStep = $dartStep
  }
}
