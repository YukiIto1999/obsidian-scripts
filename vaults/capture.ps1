#Requires -Version 7
<#
.SYNOPSIS
  Vault の設定のうち、公開を許可した項目だけをリポジトリへ写す。
#>
[CmdletBinding(SupportsShouldProcess)]
param([ValidateNotNullOrEmpty()][string]$Notes = 'D:\Notes')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/portable.ps1"

$files = Get-PortableFiles $Notes
foreach ($entry in $files.GetEnumerator()) {
  $name, $relative = $entry.Key -split '/', 2
  $source = "$Notes/$name/.obsidian/" + $relative.Replace('/portable.json', '/data.json')
  if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { continue }
  $value = Read-PortableJson $source $entry.Value -Capture
  $target = "$PSScriptRoot/$($entry.Key)"
  $json = ConvertTo-Json -InputObject $value -Depth 10
  if (Test-Path -LiteralPath $target) {
    $current = Read-PortableJson $target $entry.Value
    if ($json -ceq (ConvertTo-Json -InputObject $current -Depth 10)) { continue }
  }
  if ($PSCmdlet.ShouldProcess($target, '公開用の設定を更新')) {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
    Set-Content -LiteralPath $target -Value $json -Encoding utf8
    "更新: $($entry.Key)"
  }
}
