#Requires -Version 7

function Test-NotesText([string]$Source, [string]$Installed) {
  # ReadAllText は BOM を除く。改行以外の空白や大文字小文字の違いは残す。
  return [IO.File]::Exists($Source) -and [IO.File]::Exists($Installed) -and
    [string]::Equals([IO.File]::ReadAllText($Source).Replace("`r`n", "`n"),
                     [IO.File]::ReadAllText($Installed).Replace("`r`n", "`n"), [StringComparison]::Ordinal)
}

function Read-NotesMetadata([string]$Path) {
  if (-not [IO.File]::Exists($Path)) { return }
  try {
    ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($Path)) -AsHashtable -NoEnumerate -ErrorAction Stop
  }
  catch [ArgumentException] {
    # JSON の解析エラーには入力の一部が含まれる。呼び出し側でファイル名だけを報告する。
    return
  }
}

# ノートの本文は読まず、見つけた時点で走査を終える。
function Test-NotesContent([IO.DirectoryInfo]$Directory) {
  foreach ($item in $Directory.EnumerateFileSystemInfos()) {
    if ($item.Name -in '.obsidian', '.trash' -or $item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
    if ($item -is [IO.DirectoryInfo]) {
      if (Test-NotesContent $item) { return $true }
    } elseif ($item.Extension -eq '.md') { return $true }
  }
  return $false
}

# 同期を始められない理由を 1 行ずつ返す。自動更新で生じる版の違いは警告だけにする。
# Drive を省くと、同期しない PC として notes の側だけを調べる。
function Get-NotesVaultProblems {
  [CmdletBinding()]
  param([string]$Vaults, [string]$Notes, [string]$Drive, [string]$BookPropsVersion)

  $folders = @(Get-ChildItem -LiteralPath $Vaults -Directory)
  if (-not $folders.Count) { 'vaults に設定がありません。'; return }
  foreach ($folder in $folders) {
    $name = $folder.Name
    $source = $folder.FullName
    $target = "$Notes/$name/.obsidian"
    foreach ($rootPath in @($Drive, $Notes).Where({ $_ })) {
      if (-not [IO.Directory]::Exists("$rootPath/$name/.obsidian") -or -not (Test-NotesContent "$rootPath/$name")) {
        "$rootPath の $name に .obsidian またはノートがありません。"
      }
    }
    if (-not [IO.Directory]::Exists($target)) { continue }

    # 設定の内容は端末ごとに異なる。ノートやプラグインの data.json は開かない。
    foreach ($file in Get-ChildItem -LiteralPath $source -File -Filter '*.json') {
      if ($file.Name -ne 'community-plugins.json' -and -not [IO.File]::Exists("$target/$($file.Name)")) {
        "$name に $($file.Name) がありません。"
      }
    }
    $wanted = Read-NotesMetadata "$source/community-plugins.json"
    $enabled = Read-NotesMetadata "$target/community-plugins.json"
    if ($wanted -isnot [array] -or $enabled -isnot [array] -or $wanted.Count -ne $enabled.Count -or
        ($wanted.Where({ $enabled -cnotcontains $_ })).Count) {
      "$name の community-plugins.json を確認し、記録したプラグインを有効にしてください。"
    }

    $plugins = @(if ([IO.Directory]::Exists("$source/plugins")) { Get-ChildItem -LiteralPath "$source/plugins" -Directory })
    foreach ($id in $wanted) {
      if ($plugins.Name -cnotcontains $id) { "$name のプラグインに対応する manifest.json が vaults にありません。" }
    }
    foreach ($plugin in $plugins) {
      $id = $plugin.Name
      $dir = "$target/plugins/$id"
      $main = [IO.FileInfo]::new("$dir/main.js")
      if (-not $main.Exists -or -not $main.Length) { "$name の $id に main.js がありません。" }
      if ([IO.File]::Exists("$($plugin.FullName)/portable.json") -and -not [IO.File]::Exists("$dir/data.json")) {
        "$name の $id に data.json がありません。"
      }
      $expected = Read-NotesMetadata "$($plugin.FullName)/manifest.json"
      $actual = Read-NotesMetadata "$dir/manifest.json"
      if ($expected.id -cne $id -or -not $expected.version) {
        "vaults の $name の $id に正しい manifest.json がありません。"
      }
      elseif ($actual -isnot [Collections.IDictionary] -or $actual.id -cne $id -or
              $actual.version -isnot [string] -or $actual.version -notmatch '^\d+\.\d+\.\d+([-+][\w.+-]+)?$') {
        "$name の $id に正しい manifest.json がありません。"
      }
      else {
        if ($actual.version -cne $expected.version) {
          Write-Warning "[warn] $name の $id は記録した版 $($expected.version) と異なります。更新内容を確認してください。"
        }
        if ($id -eq 'book-props' -and $BookPropsVersion -and $actual.version -cne $BookPropsVersion) {
          Write-Warning '[warn] Book Props の拡張機能を Vault のプラグインと同じ版にそろえてください。'
        }
      }
    }
  }
}

# 配置先の Unison の profile。同期の規則は sync/notes.prf、2 つの root とログの場所は設定から作る。
function Get-NotesSyncProfile($Config, [string]$Rules) {
  $roots = "root = $($Config.Notes)`nroot = $($Config.Drive)`n"
  $log = "logfile = $($Config.Tools)\Sync\state\notes.log`n"
  $roots.Replace('\', '/') + $Rules.Replace("`r`n", "`n").TrimEnd("`n") + "`n" + $log.Replace('\', '/')
}

# 役割ごとのタスク。Enabled が偽の役割は、この PC で登録したままにしない。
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

# タスクを無効にした直後でも、実行待ち (2) や実行中 (4) の処理が残る場合がある。
function Test-NotesTaskActive([bool]$Enabled, [int]$State) {
  $Enabled -or $State -in 2,4
}

# 同じ名前でも別のコマンドを起動するタスクは書き換えない。以前の配置先からの移動は許す。
function Test-NotesTaskOwned($Spec, $Actions) {
  if (@($Actions).Count -ne 1 -or $Actions[0].Execute -notlike '?:\*\ScriptTask.exe') { return $false }
  $previous = [IO.Path]::GetDirectoryName($Actions[0].Execute)
  $relative = $Spec.Script.Substring([IO.Path]::GetDirectoryName($Spec.Runner).Length)
  $Actions[0].Arguments -eq "`"$previous$relative`""
}

# 名前だけでは判定しない。以前の配置は、確認済みの同期タスクの実行先を根拠にする。
function Test-NotesShortcutOwned([string]$TargetPath, [string]$Root, [string]$PreviousRoot) {
  $TargetPath -eq "$Root\Sync\SyncNotes.cmd" -or ($PreviousRoot -and $TargetPath -eq "$PreviousRoot\Sync\SyncNotes.cmd")
}

function Get-NotesRegisteredTasks {
  $tasks = @{}
  foreach ($task in Get-ScheduledTask -TaskPath '\') {
    if ($task.TaskName -in 'Notes Vault 同期','Notes restic バックアップ') { $tasks[$task.TaskName] = $task }
  }
  $tasks
}

# 旧版は tools 直下に設定を置いていない。初回に既存の同名ファイルを引き継がない。
function Assert-NotesInstallTarget($Layout, $Tasks, [switch]$PrepareOnly) {
  $root = $Layout.Tools
  $owner = "$root\.obsidian-scripts"
  $installed = "$root\notes.json"
  foreach ($path in $root, $owner, $installed, "$root\config.ps1") {
    if ((Test-Path -LiteralPath $path) -and ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) {
      throw "配置先にリンクを指定できません: $path"
    }
  }
  if (Test-Path -LiteralPath $owner) {
    if (-not [IO.File]::Exists($owner) -or [IO.File]::ReadAllText($owner) -cne 'obsidian-scripts') {
      throw "配置先の所有を確認できません: $root"
    }
  } elseif ((Test-Path -LiteralPath $installed) -or (Test-Path -LiteralPath "$root\config.ps1")) {
    throw "別の notes.json または config.ps1 を上書きできません。tools に専用のフォルダーを指定してください: $root"
  }
  if (-not $PrepareOnly) { return }

  # 道具の消失後も、スケジューラの予定は残り得る。新規配置と部分的な再配置にも同じ条件を課す。
  foreach ($spec in Get-NotesTaskSpecs $Layout) {
    $task = $Tasks[$spec.Name]
    if (-not $task -or $task.State -eq 'Disabled') { continue }
    if (-not @($task.Actions | Where-Object {
      ($_.Execute -and (Test-NotesPathWithin $_.Execute $root)) -or $_.Arguments -eq "`"$($spec.Script)`""
    }).Count) { continue }
    $safe = $spec.Enabled -and (Test-NotesTaskOwned $spec $task.Actions) -and
      [IO.File]::Exists($installed) -and (Test-NotesConfigEqual $Layout (Read-NotesConfig $installed)) -and
      [IO.File]::Exists($spec.Script) -and [IO.File]::Exists($spec.Runner) -and [IO.File]::Exists("$root\config.ps1")
    if ($safe -and $spec.Schedule -eq 'Backup') {
      foreach ($file in 'restic.ps1','restic.exe','notes.prf','password.dpapi') {
        if (-not [IO.File]::Exists("$root\restic\$file")) { $safe = $false; break }
      }
    }
    if ($safe -and $spec.Schedule -eq 'Sync') {
      $profilePath = "$root\Sync\state\notes.prf"
      $expected = Get-NotesSyncProfile $Layout ([IO.File]::ReadAllText("$PSScriptRoot\..\sync\notes.prf"))
      $safe = [IO.File]::Exists("$root\Sync\unison\bin\unison.exe") -and [IO.File]::Exists($profilePath) -and
        [IO.File]::ReadAllText($profilePath).Replace("`r`n", "`n") -ceq $expected
    }
    if (-not $safe) {
      throw "有効なタスク「$($spec.Name)」が配置先を参照しています。タスク スケジューラで無効にし、準備と内容の確認を終えてから bash notes activate を実行してください。"
    }
  }
}

function Get-NotesTaskProblems([xml]$Definition, [string]$Runner, [string]$ScriptPath, [ValidateSet('Sync', 'Backup')]$Schedule) {
  $task = $Definition.Task
  $triggers = $task.Triggers
  if ($task.Settings.Enabled -eq 'false' -or $triggers.ChildNodes.Enabled -contains 'false') { 'タスクまたはトリガーが無効です。' }
  if ($task.Actions.ChildNodes.Count -ne 1 -or $task.Actions.Exec.Command -ne $Runner -or
      $task.Actions.Exec.Arguments -ne "`"$ScriptPath`"") { '実行するプログラムか引数が違います。' }
  if ($Schedule -eq 'Sync') {
    $repeat = $triggers.TimeTrigger.Repetition
    if ($triggers.ChildNodes.Count -ne 2 -or -not $triggers.LogonTrigger -or $repeat.Interval -ne 'PT15M' -or $repeat.Duration) {
      'ログオン時と 15 分ごとの同期になっていません。'
    }
  }
  else {
    $daily = $triggers.CalendarTrigger
    if ($triggers.ChildNodes.Count -ne 1 -or $daily.ScheduleByDay.DaysInterval -ne '1' -or $daily.Repetition -or
        $daily.StartBoundary -notmatch 'T21:00:00(\.0+)?(Z|[+-]\d\d:\d\d)?$') { '毎日 21 時のバックアップになっていません。' }
  }
}
