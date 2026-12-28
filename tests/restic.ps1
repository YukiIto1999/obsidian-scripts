#Requires -Version 7
[CmdletBinding()]
param([string]$Tools)
$ErrorActionPreference = 'Stop'
if (-not $Tools) { throw 'テスト用の配置先を -Tools で指定してください。' }
$exe = Join-Path $Tools 'restic/restic.exe'
$backup = Join-Path $PSScriptRoot '../backup'
$root = Join-Path ([IO.Path]::GetTempPath()) "notes restic $([guid]::NewGuid())"
$localTools = Join-Path $root 'Tools'
$repository = Join-Path $root 'repository'
$passwordPath = Join-Path $localTools 'restic/password.dpapi'
$notes = Join-Path $root 'Notes'
$options = @{ Tools = $localTools; Repository = $repository }
$randomInput = [guid]::NewGuid().ToString('N')
$PSNativeCommandUseErrorActionPreference = $false

function Invoke-FixtureRestic {
  $randomInput | & $exe --no-cache -r $repository @args | Out-Null
  if ($LASTEXITCODE) { throw "テスト用 restic の終了コード: $LASTEXITCODE" }
}

# 他のリポジトリや資格情報を参照させない。
if (Test-Path Env:RESTIC_*) { throw 'RESTIC_* を設定していない PowerShell で実行してください。' }
[void][IO.Directory]::CreateDirectory("$localTools\restic")
try {
  [IO.File]::Copy($exe, "$localTools\restic\restic.exe")
  [void][IO.Directory]::CreateDirectory("$localTools\Sync\state")
  [IO.File]::Copy("$Tools\Sync\state\notes.prf", "$localTools\Sync\state\notes.prf")
  $pwsh = Join-Path $PSHOME 'pwsh.exe'
  $result = $randomInput | & $pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$backup\set-password.ps1" -Path $passwordPath 2>&1
  if ($LASTEXITCODE -or "$result".Contains($randomInput)) { throw 'パスワードの登録に失敗したか、出力に値が含まれます。' }
  $before = [IO.File]::ReadAllText($passwordPath)
  [guid]::NewGuid().ToString('N') | & $pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$backup\set-password.ps1" -Path $passwordPath *> $null
  if (-not $LASTEXITCODE -or [IO.File]::ReadAllText($passwordPath) -ne $before) { throw '既存の資格情報を保護できません。' }
  Invoke-FixtureRestic init
  $rejected = $false
  try { & "$backup\check.ps1" @options }
  catch { $rejected = $true }
  if (-not $rejected) { throw '空のリポジトリを正常と判定しました。' }

  $vaults = @(foreach ($line in Get-Content -LiteralPath "$PSScriptRoot\..\sync\notes.prf") {
    if ($line -match '^mountpoint = (.+)$') { $Matches[1] }
  })
  foreach ($vault in $vaults) {
    $dir = "$root\D\Notes\$vault"
    [void][IO.Directory]::CreateDirectory("$dir\.obsidian\plugins\sample")
    [IO.File]::WriteAllText("$dir\note.md", $vault)
    [IO.File]::WriteAllText("$dir\.obsidian\workspace.json", '{}')
    [IO.File]::WriteAllText("$dir\.obsidian\plugins\sample\main.js", 'plugin')
  }
  # Windows の絶対パス D:\Notes はスナップショット内で /D/Notes。相対パスで同じ木を作る。
  Push-Location -LiteralPath $root
  try {
    Invoke-FixtureRestic backup D --tag notes --time '2024-01-01 12:00:00'
    [IO.File]::WriteAllText("$root\D\Notes\$($vaults[0])\note.md", 'incomplete')
    Invoke-FixtureRestic backup D --tag notes-pending --time '2024-01-02 12:00:00'
  }
  finally { Pop-Location }
  $result = & "$backup\check.ps1" @options
  if ("$result".Contains($randomInput)) { throw '診断の出力にパスワードが含まれます。' }
  & "$backup\restore.ps1" @options -Source Restic -Notes $notes -WhatIf
  if (Test-Path -LiteralPath $notes) { throw 'プレビュー中に復元しました。' }
  & "$backup\restore.ps1" @options -Source Restic -Notes $notes
  foreach ($vault in $vaults) {
    if ([IO.File]::ReadAllText("$notes\$vault\note.md") -ne $vault -or
        [IO.File]::ReadAllText("$notes\$vault\.obsidian\workspace.json") -ne '{}' -or
        [IO.File]::ReadAllText("$notes\$vault\.obsidian\plugins\sample\main.js") -ne 'plugin') { throw "restic 復元漏れ: $vault" }
  }
  # スケジューラと同じ Windows PowerShell で、配備済みのコードを一時リポジトリに対して実行する。
  function Invoke-Backup {
    & "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command {
      param($script, $tools, $repo, $source)
      $ErrorActionPreference = 'Stop'
      . $script
      Backup-Notes $tools $repo $source
    } -Args "$Tools\restic\restic.ps1", $localTools, $repository, $notes
  }
  function Get-CompleteIds {
    $snapshots = $randomInput | & $exe --no-cache -r $repository snapshots --tag notes --json | ConvertFrom-Json
    if ($LASTEXITCODE) { throw 'テスト用の世代を列挙できません。' }
    $snapshots.id | Sort-Object
  }
  Invoke-Backup
  if ($LASTEXITCODE) { throw 'Windows PowerShell 5.1 でのバックアップが失敗しました。' }
  $ids = @(Get-CompleteIds)
  if ($ids.Count -ne 2) { throw '完了した世代が復元対象になっていません。' }
  $locked = [IO.File]::Open("$notes\locked.md", 'CreateNew', 'Write', 'None')
  try {
    $locked.WriteByte(1)
    $locked.Flush()
    Invoke-Backup *> $null
    if (-not $LASTEXITCODE -or (Compare-Object $ids @(Get-CompleteIds))) { throw '不完全な保存を成功として扱いました。' }
  }
  finally { $locked.Dispose() }
  [IO.Directory]::Move("$notes\$($vaults[0])", "$root\missing")
  Invoke-Backup *> $null
  if (-not $LASTEXITCODE -or (Compare-Object $ids @(Get-CompleteIds))) { throw 'Vault の欠けた世代が復元対象になりました。' }
  [IO.Directory]::Move($repository, "$root\disconnected")
  Invoke-Backup *> $null
  if (-not $LASTEXITCODE -or [IO.File]::ReadAllText("$localTools\restic\last-run.log") -notmatch '失敗: バックアップ') { throw '保存先を開けない原因がログに残りません。' }
  'テスト用リポジトリからの復元を確認しました。'
}
finally { Remove-Item -LiteralPath $root -Force -Recurse }
