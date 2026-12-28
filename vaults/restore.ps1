#Requires -Version 7
<#
.SYNOPSIS
  既存の Vault に、足りない設定ファイルだけを作る。プラグイン本体と manifest.json は戻さない。
#>
[CmdletBinding(SupportsShouldProcess)]
param([ValidateNotNullOrEmpty()][string]$Notes = 'D:\Notes')
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/portable.ps1"

$files = Get-PortableFiles $Notes
$root = (Get-Item -LiteralPath $Notes).FullName
foreach ($entry in $files.GetEnumerator()) {
  if ($entry.Key -like '*/manifest.json') { continue }
  $name, $relative = $entry.Key -split '/', 2
  $target = "$root/$name/.obsidian/" + $relative.Replace('/portable.json', '/data.json')
  if (Test-Path -LiteralPath $target -PathType Leaf) { continue }
  $source = "$PSScriptRoot/$($entry.Key)"
  $null = Read-PortableJson $source $entry.Value
  if ($PSCmdlet.ShouldProcess($target, '不足している設定を作成')) {
    [void][IO.Directory]::CreateDirectory((Split-Path -Parent $target))
    [IO.File]::Copy($source, $target, $false)
    "作成: $target"
  }
}
