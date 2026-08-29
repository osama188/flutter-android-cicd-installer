function ConvertTo-PlainSecureString {
  param([Security.SecureString]$Secure)
  if (-not $Secure) { return '' }
  $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Secure)
  try {
    return [Runtime.InteropServices.Marshal]::PtrToStringAuto($bstr)
  } finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
  }
}

function Read-InstallConfig {
  param(
    [Parameter(Mandatory)]$TargetInfo,
    [string]$ConfigFile,
    [ValidateSet('Android', 'iOS', 'Both')]
    [string]$Platform = 'Both',
    [switch]$SkipSecrets,
    [switch]$UseDefaults
  )

  if ($UseDefaults) {
    return New-InstallConfig `
      -TargetPath $TargetInfo.TargetPath `
      -PackageName $TargetInfo.PackageName `
      -BundleId $TargetInfo.BundleId `
      -FlutterVersion $TargetInfo.FlutterHint `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo $TargetInfo.GitHubRepo `
      -Platform $Platform `
      -MatchGitUrl 'https://github.com/owner/ios-certificates.git' `
      -InHouse $false `
      -DartDefineKeys @()
  }

  if ($ConfigFile) {
    $json = Get-Content -Raw $ConfigFile | ConvertFrom-Json
    $keys = @($json.dartDefineKeys)
    $dartValues = @{}
    if ($json.dartDefineValues) {
      $json.dartDefineValues.PSObject.Properties | ForEach-Object {
        $dartValues[$_.Name] = [string]$_.Value
      }
    }
    $cfgPlatform = if ($json.platform) { $json.platform } else { $Platform }
    $android = $json.android
    $ios = $json.ios
    $includeXc = [bool]($json.includeXcodeCloud)
    $syncXc = [bool]($json.syncXcodeCloudEnv)
    $xcProduct = [string]$json.xcodeCloud.productId
    $xcWorkflow = [string]$json.xcodeCloud.workflowId
    return New-InstallConfig `
      -TargetPath $TargetInfo.TargetPath `
      -PackageName ($(if ($json.packageName) { $json.packageName } else { $TargetInfo.PackageName })) `
      -BundleId ($(if ($json.bundleId) { $json.bundleId } else { $TargetInfo.BundleId })) `
      -FlutterVersion $json.flutterVersion `
      -GitHubEnvironment $json.githubEnvironment `
      -PlayStoreTrack $json.playStoreTrack `
      -GitHubRepo (Resolve-GitHubRepo -ConfigRepo ([string]$json.githubRepo) -DetectedRepo $TargetInfo.GitHubRepo) `
      -Platform $cfgPlatform `
      -MatchGitUrl ([string]$json.matchGitUrl) `
      -DartDefineKeys $keys `
      -KeystorePath ([string]$android.keystorePath) `
      -KeyAlias ([string]$android.keyAlias) `
      -KeyPassword ([string]$android.keyPassword) `
      -StorePassword ([string]$android.storePassword) `
      -ServiceAccountJsonPath ([string]$android.serviceAccountJsonPath) `
      -AscKeyId ([string]$ios.ascKeyId) `
      -AscIssuerId ([string]$ios.ascIssuerId) `
      -AscKeyPath ([string]$ios.ascKeyPath) `
      -MatchPassword ([string]$ios.matchPassword) `
      -MatchGitUsername ([string]$ios.matchGitUsername) `
      -MatchGitPat ([string]$ios.matchGitPat) `
      -InHouse ($(if ($null -ne $ios.inHouse) { [bool]$ios.inHouse } else { $false })) `
      -DartDefineValues $dartValues `
      -IncludeXcodeCloud $includeXc `
      -SyncXcodeCloudEnv $syncXc `
      -XcodeCloudProductId $xcProduct `
      -XcodeCloudWorkflowId $xcWorkflow
  }

  $cfgPlatform = $Platform
  $platformInput = Read-Host "Platform [Both] (Android/iOS/Both)"
  if (-not [string]::IsNullOrWhiteSpace($platformInput)) { $cfgPlatform = $platformInput }

  $packageName = Read-Host "Package name [$($TargetInfo.PackageName)]"
  if ([string]::IsNullOrWhiteSpace($packageName)) { $packageName = $TargetInfo.PackageName }

  $bundleId = Read-Host "Bundle ID [$($TargetInfo.BundleId)]"
  if ([string]::IsNullOrWhiteSpace($bundleId)) { $bundleId = $TargetInfo.BundleId }

  $flutterVer = Read-Host "Flutter version [$($TargetInfo.FlutterHint)]"
  if ([string]::IsNullOrWhiteSpace($flutterVer)) { $flutterVer = $TargetInfo.FlutterHint }

  $ghEnv = Read-Host 'GitHub environment [production]'
  if ([string]::IsNullOrWhiteSpace($ghEnv)) { $ghEnv = 'production' }

  $track = Read-Host 'Play Store track [internal]'
  if ([string]::IsNullOrWhiteSpace($track)) { $track = 'internal' }

  $matchUrl = ''
  $inHouse = $false
  if ($cfgPlatform -in 'iOS', 'Both') {
    $matchUrl = Read-Host 'Match certs repo URL (https://github.com/owner/ios-certificates.git)'
    $inHouseInput = Read-Host 'Apple Enterprise (in-house) account? [y/N]'
    if ($inHouseInput -eq 'y' -or $inHouseInput -eq 'Y') { $inHouse = $true }
  }

  $keysInput = Read-Host 'Dart-define keys (comma-separated) [none]'
  if ([string]::IsNullOrWhiteSpace($keysInput)) {
    $keys = @()
  } else {
    $keys = $keysInput.Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
  }

  $includeXc = $false
  $ans = Read-Host 'Include Xcode Cloud iOS path? [y/N]'
  if ($ans -eq 'y' -or $ans -eq 'Y') { $includeXc = $true }

  $syncXc = $false
  $xcProduct = ''
  $xcWorkflow = ''
  if ($includeXc) {
    $syncAns = Read-Host 'Sync dart-defines to Xcode Cloud workflow now? [y/N]'
    if ($syncAns -eq 'y' -or $syncAns -eq 'Y') {
      $syncXc = $true
      $xcProduct = Read-Host 'Xcode Cloud product ID'
      $xcWorkflow = Read-Host 'Xcode Cloud workflow ID'
    }
  }

  $keystore = ''; $saJson = ''; $alias = ''; $keyPassPlain = ''; $storePassPlain = ''
  $ascKeyId = ''; $ascIssuerId = ''; $ascKeyPath = ''
  $matchPassword = ''; $matchGitUser = ''; $matchGitPat = ''
  $dartValues = @{}

  $needsAscKeys = ($cfgPlatform -in 'iOS', 'Both') -or ($includeXc -and $syncXc)
  $needsMatchSecrets = $cfgPlatform -in 'iOS', 'Both'

  if (-not $SkipSecrets) {
    if ($cfgPlatform -in 'Android', 'Both') {
      $keystore = Read-Host 'Keystore path (.jks)'
      $saJson = Read-Host 'Service account JSON path'
      $alias = Read-Host 'Key alias'
      $keyPassPlain = ConvertTo-PlainSecureString -Secure (Read-Host 'Key password' -AsSecureString)
      $storePassPlain = ConvertTo-PlainSecureString -Secure (Read-Host 'Store password' -AsSecureString)
    }
    if ($needsAscKeys) {
      $ascKeyId = Read-Host 'ASC Key ID'
      $ascIssuerId = Read-Host 'ASC Issuer ID'
      $ascKeyPath = Read-Host 'ASC .p8 file path'
    }
    if ($needsMatchSecrets) {
      $matchPassword = ConvertTo-PlainSecureString -Secure (Read-Host 'Match password' -AsSecureString)
      $matchGitUser = Read-Host 'GitHub username for Match repo'
      $matchGitPat = ConvertTo-PlainSecureString -Secure (Read-Host 'GitHub PAT for Match repo' -AsSecureString)
    }
    foreach ($k in $keys) {
      $dartValues[$k] = ConvertTo-PlainSecureString -Secure (
        Read-Host "Value for secret $k" -AsSecureString)
    }
  }

  New-InstallConfig `
    -TargetPath $TargetInfo.TargetPath `
    -PackageName $packageName `
    -BundleId $bundleId `
    -FlutterVersion $flutterVer `
    -GitHubEnvironment $ghEnv `
    -PlayStoreTrack $track `
    -GitHubRepo $TargetInfo.GitHubRepo `
    -Platform $cfgPlatform `
    -MatchGitUrl $matchUrl `
    -DartDefineKeys $keys `
    -KeystorePath $keystore `
    -KeyAlias $alias `
    -KeyPassword $keyPassPlain `
    -StorePassword $storePassPlain `
    -ServiceAccountJsonPath $saJson `
    -AscKeyId $ascKeyId `
    -AscIssuerId $ascIssuerId `
    -AscKeyPath $ascKeyPath `
    -MatchPassword $matchPassword `
    -MatchGitUsername $matchGitUser `
    -MatchGitPat $matchGitPat `
    -InHouse $inHouse `
    -DartDefineValues $dartValues `
    -IncludeXcodeCloud $includeXc `
    -SyncXcodeCloudEnv $syncXc `
    -XcodeCloudProductId $xcProduct `
    -XcodeCloudWorkflowId $xcWorkflow
}
