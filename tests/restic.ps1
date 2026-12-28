#Requires -Version 7
[CmdletBinding()]
param([string]$Tools)
$ErrorActionPreference = 'Stop'
if (-not $Tools) { throw 'テスト用の配置先を -Tools で指定してください。' }
$exe = Join-Path $Tools 'restic/restic.exe'
$backup = Join-Path $PSScriptRoot '../backup'
$root = Join-Path ([IO.Path]::GetTempPath()) "ノート restic $([guid]::NewGuid())"
$localTools = Join-Path $root 'Tools'
$repository = Join-Path $root 'repository'
$passwordPath = Join-Path $localTools 'restic/password.dpapi'
$notes = Join-Path $root '新しい PC\個人\Notes'
$config = "$root\notes.json"
$options = @{ Config = $config }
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
  @{ notes = $notes; tools = $localTools; drive = $null; repository = $repository } |
    ConvertTo-Json | Set-Content -LiteralPath $config
  & "$PSScriptRoot\..\install.ps1" @options -PrepareOnly
  if (Test-Path -LiteralPath "$localTools\Sync") { throw 'バックアップ専用なのに同期の道具が必要です。' }
  $pwsh = Join-Path $PSHOME 'pwsh.exe'
  $result = $randomInput | & $pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$backup\set-password.ps1" -Config $config 2>&1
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
  $original = "$root\移行前の Vault"
  foreach ($vault in $vaults) {
    $dir = "$original\$vault"
    [void][IO.Directory]::CreateDirectory("$dir\.obsidian\plugins\sample")
    [IO.File]::WriteAllText("$dir\note.md", $vault)
    [IO.File]::WriteAllText("$dir\.obsidian\workspace.json", '{}')
    [IO.File]::WriteAllText("$dir\.obsidian\plugins\sample\main.js", 'plugin')
  }
  # 別の PC で保存した絶対パスを新しい配置先へ復元する。
  Invoke-FixtureRestic backup $original --tag notes --time '2024-01-01 12:00:00'
  [IO.File]::WriteAllText("$original\$($vaults[0])\note.md", 'incomplete')
  Invoke-FixtureRestic backup $original --tag notes-pending --time '2024-01-02 12:00:00'
  $result = & "$backup\check.ps1" @options
  if ("$result".Contains($randomInput)) { throw '診断の出力にパスワードが含まれます。' }
  & "$backup\restore.ps1" @options -Source Restic -Notes $notes -WhatIf
  if (Test-Path -LiteralPath "$root\新しい PC") { throw 'プレビュー中に復元先を作成しました。' }
  & "$backup\restore.ps1" @options -Source Restic -Notes $notes
  foreach ($vault in $vaults) {
    if ([IO.File]::ReadAllText("$notes\$vault\note.md") -ne $vault -or
        [IO.File]::ReadAllText("$notes\$vault\.obsidian\workspace.json") -ne '{}' -or
        [IO.File]::ReadAllText("$notes\$vault\.obsidian\plugins\sample\main.js") -ne 'plugin') { throw "restic 復元漏れ: $vault" }
  }
  # スケジューラと同じランチャー、Windows PowerShell、配置済みの設定で実行する。
  function Invoke-Backup {
    $run = Start-Process "$localTools\ScriptTask.exe" -ArgumentList "`"$localTools\restic\backup.ps1`"" -PassThru -Wait
    $run.ExitCode
  }
  function Get-CompleteIds {
    $snapshots = $randomInput | & $exe --no-cache -r $repository snapshots --tag notes --json | ConvertFrom-Json
    if ($LASTEXITCODE) { throw 'テスト用の世代を列挙できません。' }
    $snapshots.id | Sort-Object
  }
  if (Invoke-Backup) { throw 'Windows PowerShell 5.1 でのバックアップが失敗しました。' }
  & "$backup\check.ps1" @options
  $ids = @(Get-CompleteIds)
  if ($ids.Count -ne 2) { throw '完了した世代が復元対象になっていません。' }
  $locked = [IO.File]::Open("$notes\locked.md", 'CreateNew', 'Write', 'None')
  try {
    $locked.WriteByte(1)
    $locked.Flush()
    if (-not (Invoke-Backup) -or (Compare-Object $ids @(Get-CompleteIds))) { throw '不完全な保存を成功として扱いました。' }
  }
  finally { $locked.Dispose() }
  $vault = "$notes\$($vaults[0])"
  [IO.File]::Move("$vault\note.md", "$vault\.obsidian\設定.md")
  if (-not (Invoke-Backup) -or (Compare-Object $ids @(Get-CompleteIds))) { throw '設定内の Markdown だけで正常な世代になりました。' }
  [IO.File]::Move("$vault\.obsidian\設定.md", "$vault\note.md")
  [IO.Directory]::Move("$vault\.obsidian", "$root\settings")
  if (-not (Invoke-Backup) -or (Compare-Object $ids @(Get-CompleteIds))) { throw '設定がない世代が復元対象になりました。' }
  [IO.Directory]::Move("$root\settings", "$vault\.obsidian")
  [IO.Directory]::Move("$notes\$($vaults[0])", "$root\missing")
  if (-not (Invoke-Backup) -or (Compare-Object $ids @(Get-CompleteIds))) { throw 'Vault の欠けた世代が復元対象になりました。' }
  [IO.Directory]::Move($repository, "$root\disconnected")
  if (-not (Invoke-Backup) -or [IO.File]::ReadAllText("$localTools\restic\last-run.log") -notmatch '失敗: バックアップ') { throw '保存先を開けない原因がログに残りません。' }
  'テスト用リポジトリからの復元を確認しました。'
}
finally { Remove-Item -LiteralPath $root -Force -Recurse }
