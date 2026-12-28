#Requires -Version 7
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
. "$repo\backup\restic.ps1"
. "$repo\diagnostics\checks.ps1"
$root = [IO.Directory]::CreateTempSubdirectory('配置 test ').FullName
$config = "$root\notes.json"
try {
  $desktop = @{ notes = 'D:\Notes'; tools = 'D:\NotesTools'; drive = 'G:\マイドライブ\Vault'; repository = 'E:\NotesBackups\restic-notes' }
  $desktop | ConvertTo-Json | Set-Content -LiteralPath $config
  $layout = Read-NotesConfig $config
  $profileText = Get-NotesSyncProfile $layout ([IO.File]::ReadAllText("$repo\sync\notes.prf"))
  if (-not $profileText.StartsWith("root = D:/Notes`nroot = G:/マイドライブ/Vault`n") -or
      -not $profileText.EndsWith("logfile = D:/NotesTools/Sync/state/notes.log`n") -or
      (Get-ResticTree $layout.Notes) -cne '/D/Notes') { throw '以前の配置の同期先か保存した世代のパスが変わりました。' }

  $portable = @{ notes = 'C:\私の Notes'; tools = 'C:\私の NotesTools'; drive = 'C:/同期/'; repository = 'C:\保存先' }
  foreach ($sync in $true, $false) {
    foreach ($backup in $true, $false) {
      $data = $portable.Clone()
      if (-not $sync) { $data.drive = $null }
      if (-not $backup) { $data.repository = $null }
      $data | ConvertTo-Json | Set-Content -LiteralPath $config
      $layout = Read-NotesConfig $config
      $syncTask, $backupTask = Get-NotesTaskSpecs $layout
      if ($syncTask.Enabled -ne $sync -or $backupTask.Enabled -ne $backup -or
          $syncTask.Script -cne 'C:\私の NotesTools\Sync\sync.cmd' -or $backupTask.Script -cne 'C:\私の NotesTools\restic\backup.ps1') {
        throw '役割とタスクの実行先が一致しません。'
      }
      if ($sync -and $layout.Drive -cne 'C:\同期') { throw '同期先の区切りを正規化できません。' }
      if ((Get-ResticTree $layout.Notes) -cne '/C/私の Notes') { throw '保存した世代で Vault の位置を特定できません。' }
    }
  }
  $existing = @{ Execute = 'D:\旧 道具\ScriptTask.exe'; Arguments = '"D:\旧 道具\Sync\sync.cmd"' }
  if (-not (Test-NotesTaskOwned $syncTask @($existing)) -or (Test-NotesTaskOwned $backupTask @($existing))) {
    throw '古い配置と別の役割のタスクを区別できません。'
  }
  $existing.Arguments = '"D:\旧 道具\別の処理.cmd"'
  if (Test-NotesTaskOwned $syncTask @($existing)) { throw '同名の別のタスクを上書きします。' }

  # 既にある Vault を使う。同期もバックアップもしないなら、鍵も実行ファイルも配置しない。
  $data = @{ notes = "$root\ノート"; tools = "$root\道具"; drive = $null; repository = $null }
  $null = [IO.Directory]::CreateDirectory($data.notes)
  # 実行先だけ消えて登録が残った場合、prepare でタスクが動く状態にしてはいけない。
  foreach ($spec in Get-NotesTaskSpecs $data) {
    $active = @{ State = 'Ready'; Actions = @(@{ Execute = $spec.Runner; Arguments = "`"$($spec.Script)`"" }) }
    $tasks = @{ $spec.Name = $active }
    $enabled = $data.Clone()
    $enabled.drive = "$root\同期"
    $enabled.repository = "$root\保存先"
    $blocked = $false
    try { Assert-NotesInstallTarget $enabled $tasks -PrepareOnly } catch { $blocked = $_.Exception.Message -match '無効' }
    if (-not $blocked -or (Test-Path -LiteralPath $data.tools)) { throw "以前のタスクの実行先を無断で復活させました: $($spec.Name)" }
  }
  $null = [IO.Directory]::CreateDirectory($data.tools)
  foreach ($name in 'config.ps1','notes.json') {
    $file = Join-Path $data.tools $name
    [IO.File]::WriteAllText($file, 'other')
    $blocked = $false
    try { Assert-NotesInstallTarget $data @{} } catch { $blocked = $_.Exception.Message -match '上書き' }
    if (-not $blocked -or [IO.File]::ReadAllText($file) -ne 'other') { throw "別の配置の $name を保護できません。" }
    [IO.File]::Delete($file)
  }
  $data | ConvertTo-Json | Set-Content -LiteralPath $config
  if (& "$repo\prepare.ps1" -Config $config -Source Existing -Preflight) { throw 'ローカル専用の PC に鍵を要求しました。' }
  & "$repo\install.ps1" -Config $config -PrepareOnly
  if ((Test-Path "$root\道具\Sync") -or (Test-Path "$root\道具\restic") -or (Test-Path "$root\道具\ScriptTask.exe")) {
    throw '使わない役割の道具を配置しました。'
  }
  $copy = Read-NotesConfig "$root\道具\notes.json"
  if ($copy.Notes -cne $data.notes -or $copy.Tools -cne $data.tools -or $null -ne $copy.Drive -or $null -ne $copy.Repository) {
    throw 'タスク用に配置した設定が異なります。'
  }
  & "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command {
    param($tools, $notes)
    $ErrorActionPreference = 'Stop'
    . "$tools\config.ps1"
    $layout = Read-NotesConfig "$tools\notes.json"
    if ($layout.Notes -cne $notes -or $layout.Tools -cne $tools -or $null -ne $layout.Repository) { exit 1 }
  } -Args $data.tools, $data.notes
  if ($LASTEXITCODE) { throw 'Windows PowerShell 5.1 で配置した設定を読めません。' }
  $data.repository = "$root\保存先"
  $data | ConvertTo-Json | Set-Content -LiteralPath $config
  if ((& "$repo\prepare.ps1" -Config $config -Source Existing -Preflight) -cne 'password') { throw '保存先の鍵がないのに要求しません。' }
  $rejected = $false
  try { & "$repo\prepare.ps1" -Config $config -Source Drive -Preflight } catch { $rejected = $_.Exception.Message -match 'drive が null' }
  if (-not $rejected) { throw '同期しない PC で Drive を復元元に指定できました。' }

  foreach ($change in @(
    @{ notes = $null }, @{ tools = '' }, @{ drive = $false }, @{ drive = 'C:\' }, @{ drive = 'C:相対' },
    @{ repository = '\\server\share' }, @{ drive = 'C:\私の Notes\子' }, @{ repository = 'c:/私の notestools' },
    @{ repository = 'C:\同期\保存先' }, @{ tools = 'C:\道具\..\別' }, @{ notes = "C:\ノート`nroot = C:/別" },
    @{ drive = 'C:\%TEMP%' }, @{ notes = 'C:\不正. ' }, @{ typo = 'C:\別' }
  )) {
    $data = $portable.Clone()
    foreach ($key in $change.Keys) { $data[$key] = $change[$key] }
    $data | ConvertTo-Json | Set-Content -LiteralPath $config
    try { $null = Read-NotesConfig $config } catch { continue }
    throw "不正な設定を受け付けました: $($change | ConvertTo-Json -Compress)"
  }
  [IO.File]::WriteAllText($config, '{"notes":"C:/手元","tools":"C:/道具","drive":null}')
  $out = & "$PSHOME\pwsh.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$repo\doctor.ps1" -Config $config 2> "$root\error"
  if ($LASTEXITCODE -ne 1 -or $out -or (Get-Content "$root\error" -Raw) -notmatch '\[fail\].*repository') {
    throw 'キーの欠落を診断の不備として報告しません。'
  }
} finally { Remove-Item -LiteralPath $root -Force -Recurse }
