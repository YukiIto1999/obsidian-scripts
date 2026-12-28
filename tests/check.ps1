#Requires -Version 7
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
$repo = Split-Path $PSScriptRoot
$failed = [Collections.Generic.List[string]]::new()
function Invoke-Check([string]$Name, [scriptblock]$Run) {
  try {
    & $Run
    Write-Host "PASS  $Name"
  } catch {
    $failed.Add($Name)
    [Console]::Error.WriteLine("FAIL  ${Name}: $_`n$($_.ScriptStackTrace)")
  }
}
Invoke-Check 'PowerShell' {
  foreach ($path in '','diagnostics','backup','tests','vaults') {
    foreach ($item in Get-ChildItem -LiteralPath (Join-Path $repo $path) -Filter '*.ps1' -File) {
      $errors = $null
      $null = [Management.Automation.Language.Parser]::ParseFile($item.FullName, [ref]$null, [ref]$errors)
      if ($errors) { throw "$item : $errors" }
    }
  }
}
Invoke-Check '公開設定' { & "$repo\vaults\check.ps1" }
foreach ($name in 'config','vaults','recovery','doctor') { Invoke-Check $name { & "$PSScriptRoot\$name.ps1" } }
$root = [IO.Directory]::CreateTempSubdirectory('ノート test ').FullName
try {
  Invoke-Check 'setup' { & "$PSScriptRoot\setup.ps1" -Root $root }
  if ($failed.Contains('setup')) {
    [Console]::Error.WriteLine('未実行: setup が失敗したため Unison と restic を起動できません。')
  } else {
    Invoke-Check 'sync' { & "$PSScriptRoot\sync.ps1" -Root $root }
    Invoke-Check 'restic' { & "$PSScriptRoot\restic.ps1" -Tools "$root\Tools" }
  }
} finally {
  Remove-Item -LiteralPath $root -Recurse -Force
}
if ($failed.Count) { throw "失敗: $($failed -join ', ')" }
