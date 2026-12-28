#Requires -Version 7
$ErrorActionPreference = 'Stop'
$restore = Join-Path $PSScriptRoot '../backup/restore.ps1'
$profileLines = Get-Content -LiteralPath (Join-Path $PSScriptRoot '../sync/notes.prf')
$vaults = @(foreach ($line in $profileLines) { if ($line -match '^mountpoint = (.+)$') { $Matches[1] } })
$root = Join-Path ([IO.Path]::GetTempPath()) "notes recovery $([guid]::NewGuid())"
$drive = Join-Path $root 'Drive'
$notes = Join-Path $root 'Notes'

function Assert-Rejected([scriptblock]$Action) {
  try { & $Action }
  catch { return }
  throw '復元を拒否しませんでした。'
}

try {
  foreach ($vault in $vaults) {
    $dir = Join-Path $drive $vault
    [void][IO.Directory]::CreateDirectory("$dir\.obsidian\plugins\sample")
    [IO.File]::WriteAllText("$dir\[sample].md", $vault)
    [IO.File]::WriteAllText("$dir\.obsidian\plugins\sample\main.js", 'plugin')
    [IO.File]::WriteAllText("$dir\.obsidian\plugins\sample\data.json", '{}')
  }
  $ignored = @(
    "$($vaults[0])/.obsidian/workspace.json", "$($vaults[0])/device-lock-phone", "$($vaults[0])/temp.nosync.md",
    "$($vaults[0])/download.tacitpart", '書庫/.obsidian/plugins/book-props/data.json'
  )
  foreach ($file in $ignored) {
    [void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName("$drive\$file"))
    [IO.File]::WriteAllText("$drive\$file", 'device')
  }
  $source = Join-Path $drive $vaults[-1]
  $config = "$root\notes.json"
  @{ notes = "$root\通常の配置"; drive = $drive; tools = "$root\Tools"; repository = $null } |
    ConvertTo-Json | Set-Content -LiteralPath $config
  $options = @{ Source = 'Drive'; Config = $config; Notes = $notes }
  & $restore @options -WhatIf
  if (@(Get-ChildItem -Force -LiteralPath $root).Count -ne 2) { throw '-WhatIf で書き込みました。' }
  Assert-Rejected { & $restore -Source Drive -Config $config -Notes "$source\nested" }
  Assert-Rejected { & $restore -Source Restic -Config $config -Notes $notes }
  if (Test-Path -LiteralPath "$source\nested") { throw '復元元の中に書き込みました。' }

  [void][IO.Directory]::CreateDirectory($notes)
  Assert-Rejected { & $restore @options }
  [IO.Directory]::Delete($notes)
  [IO.File]::Move("$source\[sample].md", "$root\note")
  Assert-Rejected { & $restore @options }
  [IO.File]::Move("$root\note", "$source\[sample].md")
  [IO.Directory]::Move($source, "$root\missing")
  Assert-Rejected { & $restore @options }
  [IO.Directory]::Move("$root\missing", $source)
  [IO.Directory]::Move("$source\.obsidian", "$root\settings")
  Assert-Rejected { & $restore @options }
  [IO.Directory]::Move("$root\settings", "$source\.obsidian")
  [void][IO.Directory]::CreateDirectory("$drive\unexpected")
  Assert-Rejected { & $restore @options }
  [IO.Directory]::Delete("$drive\unexpected")

  [void][IO.Directory]::CreateDirectory("$root\outside")
  [IO.File]::WriteAllText("$root\outside\keep", 'safe')
  $link = New-Item -ItemType Junction -Path "$source\link" -Target "$root\outside"
  Assert-Rejected { & $restore @options }
  [IO.Directory]::Delete($link.FullName)
  $link = New-Item -ItemType Junction -Path "$root\別名" -Target "$root\outside"
  Assert-Rejected { & $restore -Source Drive -Config $config -Notes "$root\別名\未作成\Notes" }
  [IO.Directory]::Delete($link.FullName)
  if (Test-Path -LiteralPath "$root\outside\未作成") { throw 'リンク先に親フォルダーを作成しました。' }
  if ([IO.File]::ReadAllText("$root\outside\keep") -ne 'safe') { throw 'リンク先の内容が変わりました。' }

  $lock = [IO.File]::Open("$source\[sample].md", 'Open', 'Read', 'None')
  try { Assert-Rejected { & $restore @options } }
  finally { $lock.Dispose() }
  if (@(Get-ChildItem -Force -LiteralPath $root).Count -ne 3) { throw '失敗時に復元先か作業用フォルダーが残りました。' }

  $notes = $options.Notes = "$root\個人\Notes"
  & $restore @options
  foreach ($vault in $vaults) {
    if ([IO.File]::ReadAllText("$notes\$vault\[sample].md") -ne $vault -or
        [IO.File]::ReadAllText("$notes\$vault\.obsidian\plugins\sample\main.js") -ne 'plugin' -or
        [IO.File]::ReadAllText("$notes\$vault\.obsidian\plugins\sample\data.json") -ne '{}') { throw "復元漏れ: $vault" }
  }
  foreach ($file in $ignored) {
    if ((Test-Path -LiteralPath "$notes\$file") -or [IO.File]::ReadAllText("$drive\$file") -ne 'device') { throw "同期対象外: $file" }
  }
  [IO.File]::WriteAllText("$notes\$($vaults[0])\[sample].md", 'local')
  Assert-Rejected { & $restore @options }
  if ([IO.File]::ReadAllText("$notes\$($vaults[0])\[sample].md") -ne 'local') { throw '既存のノートが変わりました。' }
  'Drive からの復元と上書き防止を確認しました。'
}
finally { Remove-Item -LiteralPath $root -Force -Recurse }
