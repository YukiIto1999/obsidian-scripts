#Requires -Version 7
[CmdletBinding()]
param([Parameter(Mandatory)][string]$Config)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\restic.ps1"

$settings = Read-NotesConfig $Config
if (-not $settings.Repository) { throw '設定の repository が null なので、この PC ではバックアップを使いません。' }
$snapshot = Get-NotesSnapshot $settings.Tools $settings.Repository (Get-NotesProfile).Vaults
"restic: notes の最新の世代 $($snapshot.Id.Substring(0, 8)) で $($snapshot.Tree) を確認しました。"
