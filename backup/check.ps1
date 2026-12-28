#Requires -Version 7
[CmdletBinding()]
param(
  [string]$Tools = 'D:\NotesTools',
  [string]$Repository = 'E:\NotesBackups\restic-notes'
)
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\restic.ps1"

$id = Get-NotesSnapshot $Tools $Repository (Get-NotesProfile).Vaults
"restic: notes の最新の世代 $($id.Substring(0, 8)) で /D/Notes を確認しました。"
