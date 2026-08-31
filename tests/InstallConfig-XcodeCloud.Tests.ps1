. "$PSScriptRoot/../lib/InstallConfig.ps1"

Describe 'Get-XcodeCloudDartDefinesShellBlocks' {
  It 'empty keys write empty dart_defines.json and still use dart-define-from-file' {
    $b = Get-XcodeCloudDartDefinesShellBlocks -Keys @()
    $b.EnvFailFast | Should Be ''
    $b.JqBlock | Should Match "echo '\{\}' > dart_defines.json"
    $b.FlutterDefineFlags | Should Match 'dart-define-from-file'
    $b.AssertDartDefines | Should Match "DART_DEFINES='"
    $b.AssertDartDefines | Should Not Match 'DART_DEFINES=\.'
  }
  It 'two keys emit env checks and jq' {
    $b = Get-XcodeCloudDartDefinesShellBlocks -Keys @('API_URL','API_KEY')
    $b.EnvFailFast | Should Match 'API_URL'
    $b.EnvFailFast | Should Match 'API_KEY'
    $b.JqBlock | Should Match '--arg API_URL'
    $b.FlutterDefineFlags | Should Match 'dart-define-from-file'
    $b.AssertDartDefines | Should Match 'DART_DEFINES'
  }
}
