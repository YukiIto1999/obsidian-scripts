#Requires -Version 7
<#
.SYNOPSIS
  リポジトリの vaults/ に公開を許可していないファイルや設定があれば失敗する。
#>
[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/portable.ps1"

$files = Get-PortableFiles
$allowed = @('README.md', 'capture.ps1', 'restore.ps1', 'portable.ps1', 'check.ps1') + $files.Keys
foreach ($item in Get-ChildItem -LiteralPath $PSScriptRoot -Force -Recurse) {
  $relative = [IO.Path]::GetRelativePath($PSScriptRoot, $item.FullName).Replace('\', '/')
  # WSL の共有では通常のディレクトリも HardLink と表示される。
  if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
      (-not $item.PSIsContainer -and ($item.LinkType -or $relative -cnotin $allowed))) {
    throw 'vaults/ に公開対象外のファイルかリンクがあります。'
  }
}
foreach ($entry in $files.GetEnumerator()) {
  $null = Read-PortableJson "$PSScriptRoot/$($entry.Key)" $entry.Value
}
"Vault の公開設定: $($files.Count) 件"
