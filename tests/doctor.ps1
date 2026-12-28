#Requires -Version 7
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/../diagnostics/checks.ps1"

$temp = [IO.Path]::Combine([IO.Path]::GetTempPath(), [IO.Path]::GetRandomFileName())
$vaults = "$temp/vaults"
$notes = "$temp/Notes"
$drive = "$temp/Drive"
$tracked = "$vaults/本棚"
$installed = "$notes/本棚/.obsidian"
$plugin = "$installed/plugins/books"
try {
  foreach ($dir in "$tracked/plugins/books", $plugin, "$drive/本棚/.obsidian", "$notes/本棚/本") {
    $null = [IO.Directory]::CreateDirectory($dir)
  }
  [IO.File]::WriteAllText("$drive/本棚/記録.md", 'phone')
  [IO.File]::WriteAllText("$notes/本棚/本/記録.md", 'desktop')
  foreach ($dir in $tracked, $installed) {
    [IO.File]::WriteAllText("$dir/app.json", '{}')
    [IO.File]::WriteAllText("$dir/community-plugins.json", '["books"]')
    [IO.File]::WriteAllText("$dir/plugins/books/manifest.json", '{"id":"books","version":"1.2.0"}')
  }
  [IO.File]::WriteAllText("$plugin/main.js", 'throw new Error();')
  [IO.File]::WriteAllText("$tracked/plugins/books/portable.json", '{}')
  [IO.File]::WriteAllText("$plugin/data.json", '{"local":true}')
  if (Get-NotesVaultProblems $vaults $notes $drive) { throw '両側の Vault と必要なプラグインがそろっているのに失敗しました。' }

  [IO.Directory]::Delete("$drive/本棚", $true)
  if (Get-NotesVaultProblems $vaults $notes) { throw '同期しない PC でも Drive を要求しました。' }
  if (-not (Get-NotesVaultProblems $vaults $notes $drive)) { throw 'Drive に Vault がないのに同期を許可しました。' }
  $null = [IO.Directory]::CreateDirectory("$drive/本棚/.obsidian")
  if (-not (Get-NotesVaultProblems $vaults $notes $drive)) { throw '空の Vault との同期を許可しました。' }
  [IO.File]::WriteAllText("$drive/本棚/記録.md", 'phone')
  [IO.File]::WriteAllText("$plugin/manifest.json", '{"id":"books","version":"1.1.0"}')
  if (Get-NotesVaultProblems $vaults $notes $drive -WarningVariable drift -WarningAction SilentlyContinue) {
    throw '有効なプラグインの版の違いだけで同期を止めました。'
  }
  if (-not ($drift -like '*books*1.2.0*')) { throw '記録したプラグインの版を警告に表示してください。' }

  [IO.File]::WriteAllText("$installed/community-plugins.json", '[]')
  [IO.File]::Delete("$plugin/main.js")
  [IO.File]::Delete("$plugin/data.json")
  $problems = @(Get-NotesVaultProblems $vaults $notes $drive -WarningAction SilentlyContinue)
  foreach ($missing in '本棚', 'community-plugins.json', 'main.js', 'data.json') {
    if (-not ($problems -like "*$missing*")) { throw "Vault の不備を見逃しました: $missing" }
  }
  [IO.File]::WriteAllText("$plugin/manifest.json", '{invalid-local-value')
  $problems = @(Get-NotesVaultProblems $vaults $notes $drive)
  if (-not ($problems -like '*manifest.json*') -or ($problems -like '*invalid-local-value*')) {
    throw '壊れた manifest.json は内容を表示せずに報告してください。'
  }

  # プラグインのない Vault でも、空の配列と設定ファイルの欠落は区別する。
  [IO.Directory]::Delete("$tracked/plugins", $true)
  [IO.Directory]::Delete("$installed/plugins", $true)
  [IO.File]::WriteAllText("$tracked/community-plugins.json", '[]')
  if (Get-NotesVaultProblems $vaults $notes $drive) { throw '空のプラグイン一覧を拒否しました。' }
  [IO.File]::Delete("$installed/community-plugins.json")
  if (-not (Get-NotesVaultProblems $vaults $notes $drive)) { throw 'プラグイン一覧の欠落を見逃しました。' }

  $source = "$temp/source.ps1"
  $copy = "$temp/copy.ps1"
  [IO.File]::WriteAllText($source, "'日本語'`n'Ab'`n")
  [IO.File]::WriteAllText($copy, "'日本語'`r`n'Ab'`r`n", [Text.UTF8Encoding]::new($true))
  if (-not (Test-NotesText $source $copy)) { throw 'BOM と改行だけの違いを変更と判定しました。' }
  [IO.File]::WriteAllText($copy, "'日本語'`n'ab'`n")
  if (Test-NotesText $source $copy) { throw '大文字と小文字の違いを見逃しました。' }
}
finally {
  if ([IO.Directory]::Exists($temp)) { [IO.Directory]::Delete($temp, $true) }
}

[xml]$sync = @'
<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <Triggers>
    <TimeTrigger><Repetition><Interval>PT15M</Interval></Repetition><Enabled>true</Enabled></TimeTrigger>
    <LogonTrigger><Enabled>true</Enabled></LogonTrigger>
  </Triggers>
  <Settings><Enabled>true</Enabled></Settings>
  <Actions><Exec><Command>D:\ScriptTask.exe</Command><Arguments>"D:\sync.cmd"</Arguments></Exec></Actions>
</Task>
'@
[xml]$backup = @'
<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <Triggers><CalendarTrigger><StartBoundary>2026-01-01T21:00:00</StartBoundary><ScheduleByDay><DaysInterval>1</DaysInterval></ScheduleByDay></CalendarTrigger></Triggers>
  <Actions><Exec><Command>D:\ScriptTask.exe</Command><Arguments>"D:\backup.ps1"</Arguments></Exec></Actions>
</Task>
'@
$runner = 'D:\ScriptTask.exe'
if (Get-NotesTaskProblems $sync $runner 'D:\sync.cmd' Sync) { throw '正しい同期タスクを拒否しました。' }
if (Get-NotesTaskProblems $backup $runner 'D:\backup.ps1' Backup) { throw '毎日 21 時のタスクを拒否しました。' }
if (-not (Get-NotesTaskProblems $sync $runner 'D:\other.cmd' Sync)) { throw '別のスクリプトを実行するタスクを見逃しました。' }
$sync.Task.Triggers.LogonTrigger.Enabled = 'false'
if (-not (Get-NotesTaskProblems $sync $runner 'D:\sync.cmd' Sync)) { throw 'ログオン時の同期が無効です。' }
$sync.Task.Triggers.LogonTrigger.Enabled = 'true'
$sync.Task.Triggers.TimeTrigger.Repetition.Interval = 'PT1H'
if (-not (Get-NotesTaskProblems $sync $runner 'D:\sync.cmd' Sync)) { throw '同期間隔の違いを見逃しました。' }
$backup.Task.Triggers.CalendarTrigger.StartBoundary = '2026-01-01T09:00:00'
if (-not (Get-NotesTaskProblems $backup $runner 'D:\backup.ps1' Backup)) { throw '実行時刻の違いを見逃しました。' }
if ((Test-NotesTaskActive $false 1) -or -not (Test-NotesTaskActive $true 3) -or -not (Test-NotesTaskActive $false 4)) {
  throw '使わない役割の予定や実行中のタスクを判定できません。'
}
if ((Test-NotesShortcutOwned 'C:\Other\Sync\SyncNotes.cmd' 'C:\道具' 'D:\旧 配置') -or
    -not (Test-NotesShortcutOwned 'D:\旧 配置\Sync\SyncNotes.cmd' 'C:\道具' 'D:\旧 配置') -or
    -not (Test-NotesShortcutOwned 'C:\道具\Sync\SyncNotes.cmd' 'C:\道具')) {
  throw '別のショートカットと以前の同期用ショートカットを区別できません。'
}
'診断のテストに合格しました。'
