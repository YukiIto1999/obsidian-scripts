#Requires -Version 7
<#
.SYNOPSIS
  Windows で Vault、同期、バックアップ、ブラウザー拡張の配置を確認します。設定は変更しません。
.PARAMETER CheckBackup
  この Windows ユーザーで restic の保存先を開き、スナップショットを確認します。
  指定しないときは password.dpapi を開きません。
.EXAMPLE
  pwsh -NoProfile -ExecutionPolicy Bypass -File .\doctor.ps1 -CheckBackup
.NOTES
  終了コードは正常（警告のみを含む）なら 0、不備があれば 1、診断を完了できなければ 2 です。
#>
[CmdletBinding()]
param([switch]$CheckBackup)
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
$failed = $false

function Show-Check([string]$Name, [bool]$OK, [string]$Fix) {
  if ($OK) { "[pass] $Name" }
  else {
    $script:failed = $true
    [Console]::Error.WriteLine("[fail] ${Name}: $Fix")
  }
}

function Show-Task([string]$Name, [string]$ScriptPath, [string]$Schedule) {
  try { $registered = $taskFolder.GetTask($Name) }
  catch [IO.FileNotFoundException], [Runtime.InteropServices.COMException] {
    Show-Check $Name $false 'タスクを取得できません。登録とアクセス権を確認してください。'
    return
  }
  $issues = @(Get-NotesTaskProblems $registered.Xml $runner $ScriptPath $Schedule)
  Show-Check $Name (!$issues.Count) "$($issues -join ' ') install.ps1 で登録し直してください。"
  $result = $registered.LastTaskResult
  switch ($result) {
    0 { "[pass] $Name の前回の実行結果: 正常終了" }
    0x41301 { "[warn] $Name は実行中です。終了後に再確認してください。" }
    0x41303 { "[warn] $Name はまだ実行されていません。初回の実行後に再確認してください。" }
    0x41325 { "[warn] $Name は実行待ちです。終了後に再確認してください。" }
    default { Show-Check "$Name の前回の実行結果" $false ('0x{0:X}。タスクの履歴と {1}\task-errors.log を確認してください。' -f $result, $root) }
  }
}

try {
  if (-not $IsWindows) {
    Show-Check '実行環境' $false 'Windows の PowerShell 7 で実行してください。'
    exit 1
  }
  . "$PSScriptRoot/diagnostics/checks.ps1"
  . "$PSScriptRoot/tools.ps1"
  $root = 'D:\NotesTools'
  $notes = 'D:\Notes'
  $drive = 'G:\マイドライブ\Vault'
  $repository = 'E:\NotesBackups\restic-notes'
  $runner = "$root\ScriptTask.exe"
  $reinstall = 'bash notes prepare existing で配置し直してください。'

  Show-Check 'Windows PowerShell 5.1' ([IO.File]::Exists("$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe")) 'Windows の PowerShell を有効にしてください。'
  Show-Check 'Obsidian' ([IO.File]::Exists("$env:LOCALAPPDATA\Programs\Obsidian\Obsidian.exe") -or
    [IO.File]::Exists("$env:ProgramFiles\Obsidian\Obsidian.exe")) 'Obsidian をインストールしてください。'
  Show-Check 'Vivaldi' ([IO.File]::Exists("$env:LOCALAPPDATA\Vivaldi\Application\vivaldi.exe") -or
    [IO.File]::Exists("$env:ProgramFiles\Vivaldi\Application\vivaldi.exe") -or
    [IO.File]::Exists("${env:ProgramFiles(x86)}\Vivaldi\Application\vivaldi.exe")) 'Vivaldi をインストールしてください。'
  Show-Check $notes ([IO.Directory]::Exists($notes)) 'D: を確認し、Vault を復元してください。'
  Show-Check $drive ([IO.Directory]::Exists($drive)) 'Google ドライブを G: に接続してください。'
  Show-Check $repository ([IO.Directory]::Exists($repository)) 'バックアップ用ディスクを E: に接続し、保存先を確認してください。'

  $companion = Read-NotesMetadata "$root/BookProps/chrome/manifest.json"
  Show-Check 'Book Props 拡張機能' ($companion.version -is [string] -and $companion.version -match '^\d+(\.\d+){0,3}$' -and
    [IO.File]::Exists("$root/BookProps/chrome/worker.js")) 'bash notes prepare existing で配置してください。'
  $issues = @(Get-NotesVaultProblems -Vaults "$PSScriptRoot/vaults" -Notes $notes -Drive $drive -BookPropsVersion $companion.version)
  Show-Check 'Vault とプラグイン' (!$issues.Count) ("vaults/README.md を確認してください。`n  " + ($issues -join "`n  "))

  $resticOK = $false
  foreach ($tool in Get-NotesTools $root) {
    $ok = [IO.File]::Exists($tool.Exe) -and (Get-FileHash -LiteralPath $tool.Exe).Hash -eq $tool.ExeSha256
    Show-Check "$($tool.Name) の SHA-256" $ok $reinstall
    if ($tool.Exe -eq "$root\restic\restic.exe") { $resticOK = $ok }
  }
  Show-Check 'ScriptTask.exe' ([IO.File]::Exists($runner) -and
    [Diagnostics.FileVersionInfo]::GetVersionInfo($runner).ProductVersion -eq (Get-FileHash -LiteralPath "$PSScriptRoot/ScriptTask.cs").Hash) $reinstall
  foreach ($file in 'sync.cmd', 'SyncNotes.cmd') {
    Show-Check $file (Test-NotesText "$PSScriptRoot/sync/$file" "$root/Sync/$file") $reinstall
  }
  Show-Check 'notes.prf' (Test-NotesText "$PSScriptRoot/sync/notes.prf" "$root/Sync/state/notes.prf") $reinstall
  foreach ($file in 'backup.ps1', 'restic.ps1') {
    Show-Check $file (Test-NotesText "$PSScriptRoot/backup/$file" "$root/restic/$file") $reinstall
  }
  Show-Check 'password.dpapi の有無' ([IO.File]::Exists("$root/restic/password.dpapi")) 'backup/README.md に従ってパスワードを設定してください。'
  if ($CheckBackup) {
    if ($resticOK) {
      try {
        & "$PSScriptRoot/backup/check.ps1" *> $null
        Show-Check 'restic の保存先とスナップショット' $true
      }
      catch { Show-Check 'restic の保存先とスナップショット' $false 'backup/check.ps1 で保存先と認証を確認してください。' }
    }
    else { Show-Check 'バックアップの確認' $false '正しい restic.exe がないため実行しませんでした。' }
  }

  $scheduler = New-Object -ComObject Schedule.Service
  $scheduler.Connect()
  $taskFolder = $scheduler.GetFolder('\')
  Show-Task 'Notes Vault 同期' "$root\Sync\sync.cmd" Sync
  Show-Task 'Notes restic バックアップ' "$root\restic\backup.ps1" Backup

  $link = [IO.Path]::Combine([Environment]::GetFolderPath('Desktop'), 'ノートを同期.lnk')
  $shortcutOK = $false
  if ([IO.File]::Exists($link)) {
    # 既存のリンクを開くだけで Save は呼ばない。
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
    $shortcutOK = $shortcut.TargetPath -eq "$root\Sync\SyncNotes.cmd" -and -not $shortcut.Arguments -and $shortcut.WorkingDirectory -eq "$root\Sync"
  }
  Show-Check 'デスクトップの「ノートを同期」' $shortcutOK '同期対象を確認してから bash notes activate で登録し直してください。'

  $built = "$PSScriptRoot/clipper/dist/manifest.json"
  Show-Check 'Notes Clipper' ((Test-NotesText $built "$root/Clipper/dist/manifest.json") -and
    (Read-NotesMetadata $built).version -match '^\d+(\.\d+){0,3}$' -and
    [IO.File]::Exists("$root/Clipper/dist/popup.js") -and [IO.File]::Exists("$root/Clipper/dist/background.js")) 'bash notes prepare existing でビルドと配置をやり直してください。'
  '[warn] vivaldi://extensions で両方の拡張機能が有効か確認し、Book Props は Vault と手動でペアリングしてください。'
}
catch {
  # 例外の本文には読み込んだデータや引数が含まれ得る。
  [Console]::Error.WriteLine("[fail] 診断を完了できませんでした。$([IO.Path]::GetFileName($_.InvocationInfo.ScriptName)) の $($_.InvocationInfo.ScriptLineNumber) 行目を確認してください（$($_.Exception.GetType().Name)）。")
  exit 2
}
if ($failed) { exit 1 }
exit 0
