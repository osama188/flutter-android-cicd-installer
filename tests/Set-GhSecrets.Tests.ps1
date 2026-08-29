. "$PSScriptRoot/../lib/InstallConfig.ps1"
. "$PSScriptRoot/../lib/Set-GhSecrets.ps1"

Describe 'Invoke-SetGhSecrets dart-defines' {
  BeforeAll {
    function global:gh { param($args) return }
  }

  BeforeEach {
    Mock Ensure-GhEnvironment {}
  }

  It 'WhatIf lists dart-define secrets when Platform Both and IncludeXcodeCloud' {
    $cfg = New-InstallConfig `
      -TargetPath $TestDrive `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -Platform 'Both' `
      -IncludeXcodeCloud $true `
      -DartDefineKeys @('API_URL') `
      -DartDefineValues @{ API_URL = 'https://api.example.com' } `
      -AscKeyId 'KEY' `
      -AscIssuerId 'ISSUER' `
      -AscKeyPath 'C:\keys\AuthKey.p8' `
      -MatchPassword 'match-pass' `
      -MatchGitUsername 'user'

    $names = Invoke-SetGhSecrets -Config $cfg -WhatIf
    ($names -contains 'API_URL') | Should Be $true
  }

  It 'WhatIf skips dart-define secrets for Android-only IncludeXcodeCloud (XC-only)' {
    $cfg = New-InstallConfig `
      -TargetPath $TestDrive `
      -PackageName 'com.example.app' `
      -FlutterVersion '3.44.9' `
      -GitHubEnvironment 'production' `
      -PlayStoreTrack 'internal' `
      -GitHubRepo 'owner/repo' `
      -Platform 'Android' `
      -IncludeXcodeCloud $true `
      -DartDefineKeys @('API_URL') `
      -DartDefineValues @{ API_URL = 'https://api.example.com' }

    $names = Invoke-SetGhSecrets -Config $cfg -WhatIf
    ($names -contains 'API_URL') | Should Be $false
  }
}
