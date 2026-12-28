# 導入先の notes.json の notes を restic で repository へ保存し、古い世代を整理する。
# タスク「Notes restic バックアップ」が Windows PowerShell 5.1 で毎晩 21 時に実行する。
$ErrorActionPreference = 'Stop'

. "$PSScriptRoot\restic.ps1"
$tools = Split-Path -Parent $PSScriptRoot
$config = Read-NotesConfig "$tools\notes.json"
if ($config.Tools -ne (Get-LocalPath $tools)) { throw "notes.json の tools がこの場所と違います: $tools" }
if (-not $config.Repository) { throw 'この PC ではバックアップを無効にしています。bash notes activate でタスクを無効にしてください。' }
Backup-Notes $config.Tools $config.Repository $config.Notes
