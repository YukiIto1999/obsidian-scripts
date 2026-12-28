#Requires -Version 7

# 登録・診断・復元は、使わなくなった役割も含めて同じタスクを調べる。
function Get-NotesTaskSpecs($Config) {
  $runner = "$($Config.Tools)\ScriptTask.exe"
  [pscustomobject]@{
    Name = 'Notes Vault 同期'; Schedule = 'Sync'; Enabled = [bool]$Config.Drive; Runner = $runner
    Script = "$($Config.Tools)\Sync\sync.cmd"; Description = "$($Config.Notes) の Vault を $($Config.Drive) と同期"
  }
  [pscustomobject]@{
    Name = 'Notes restic バックアップ'; Schedule = 'Backup'; Enabled = [bool]$Config.Repository; Runner = $runner
    Script = "$($Config.Tools)\restic\backup.ps1"; Description = "$($Config.Notes) を $($Config.Repository) へ暗号化して世代保存"
  }
}

function Get-NotesRegisteredTasks {
  $tasks = @{}
  foreach ($task in Get-ScheduledTask -TaskPath '\') { $tasks[$task.TaskName] = $task }
  $tasks
}

# 同じ名前でも別のコマンドを起動するタスクは書き換えない。以前の配置先からの移動は許す。
function Test-NotesTaskOwned($Spec, $Actions) {
  if (@($Actions).Count -ne 1 -or $Actions[0].Execute -notlike '?:\*\ScriptTask.exe') { return $false }
  $previous = [IO.Path]::GetDirectoryName($Actions[0].Execute)
  $relative = $Spec.Script.Substring([IO.Path]::GetDirectoryName($Spec.Runner).Length)
  $Actions[0].Arguments -eq "`"$previous$relative`""
}

function Test-NotesShortcutOwned([string]$TargetPath, [string]$Root, [string]$PreviousRoot) {
  $TargetPath -eq "$Root\Sync\SyncNotes.cmd" -or ($PreviousRoot -and $TargetPath -eq "$PreviousRoot\Sync\SyncNotes.cmd")
}

function Assert-RecoveryTasksDisabled($Config, [string]$Notes) {
  if ($Notes -ne $Config.Notes) { return }
  $tasks = Get-NotesRegisteredTasks
  foreach ($spec in Get-NotesTaskSpecs $Config) {
    $task = $tasks[$spec.Name]
    if (-not $task -or $task.State -eq 'Disabled') { continue }
    # tools を移動していても、以前のタスクが同じ Vault を指していれば止める。
    if (([string]$task.Description).StartsWith("$Notes ", [StringComparison]::OrdinalIgnoreCase) -or
        @($task.Actions | Where-Object { $_.Execute -and (Test-NotesPathWithin $_.Execute $Config.Tools) }).Count) {
      throw '復元前にタスク スケジューラでノートの同期とバックアップを無効にしてください。'
    }
    Write-Warning "別の配置のタスク「$($task.TaskName)」が有効です（$(@($task.Actions | ForEach-Object { $_.Execute }) -join ', ')）。復元先と関係しないか確認してください。"
  }
}
