# D:\Notes を restic で E:\NotesBackups\restic-notes へ保存し、古い世代を整理する。
# タスク「Notes restic バックアップ」が Windows PowerShell 5.1 で毎晩 21 時に実行する。
$ErrorActionPreference = 'Stop'

. "$PSScriptRoot\restic.ps1"
Backup-Notes 'D:\NotesTools' 'E:\NotesBackups\restic-notes' 'D:\Notes'
