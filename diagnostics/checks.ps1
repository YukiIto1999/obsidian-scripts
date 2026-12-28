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
function Get-NotesVaultProblems {
  [CmdletBinding()]
  param([string]$Vaults, [string]$Notes, [string]$Drive, [string]$BookPropsVersion)

  $folders = @(Get-ChildItem -LiteralPath $Vaults -Directory)
  if (-not $folders.Count) { 'vaults に設定がありません。'; return }
  foreach ($folder in $folders) {
    $name = $folder.Name
    $source = $folder.FullName
    $target = "$Notes/$name/.obsidian"
    foreach ($rootPath in $Drive, $Notes) {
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
