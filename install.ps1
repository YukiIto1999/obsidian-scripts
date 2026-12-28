#Requires -Version 7
<#
.SYNOPSIS
  設定ファイルの tools へ、この PC で使う役割（同期、バックアップ）の仕組みを配置し、タスクとショートカットを登録する。

.DESCRIPTION
  -PrepareOnly で道具だけを配置する。登録前に Vault と、使う役割の同期先とバックアップの読み出しを確認する。
  設定で null にした役割のタスクは削除せずに無効にし、その役割のデスクトップのショートカットを消す。
  Unison の同期状態と restic のパスワードには触れない。-WhatIf で変更内容を表示する。
#>
[CmdletBinding(SupportsShouldProcess)]
param(
  [Parameter(Mandatory)][string]$Config,
  [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
Add-Type -AssemblyName System.IO.Compression.FileSystem

$repo = $PSScriptRoot
. "$repo\tools.ps1"
. "$repo\config.ps1"
. "$repo\diagnostics\checks.ps1"
$settings = Read-NotesConfig $Config
$root = $settings.Tools

function Install-Tool([hashtable]$Tool) {
  if ((Test-Path -LiteralPath $Tool.Exe) -and (Get-FileHash -LiteralPath $Tool.Exe).Hash -eq $Tool.ExeSha256 -and
      (-not $Tool.Entry.EndsWith('/') -or (Test-Path -LiteralPath (Join-Path (Split-Path $Tool.Exe) 'libwinpthread-1.dll')))) {
    Write-Host "変更なし: $($Tool.Name)"
    return
  }
  if (-not $PSCmdlet.ShouldProcess($Tool.Exe, "$($Tool.Name) を配置")) { return }
  $zip = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName() + '.zip')
  try {
    Invoke-WebRequest -Uri $Tool.Url -OutFile $zip
    if ((Get-FileHash -LiteralPath $zip).Hash -ne $Tool.ZipSha256) { throw "$($Tool.Name) の配布物の SHA-256 が一致しません。" }
    $archive = [IO.Compression.ZipFile]::OpenRead($zip)
    try {
      if ($Tool.Entry.EndsWith('/')) {
        $dir = Split-Path -Parent $Tool.Exe
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        foreach ($e in $archive.Entries | Where-Object { $_.FullName.StartsWith($Tool.Entry) -and $_.Name }) {
          [IO.Compression.ZipFileExtensions]::ExtractToFile($e, (Join-Path $dir $e.FullName.Substring($Tool.Entry.Length)), $true)
        }
      }
      else {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Tool.Exe) | Out-Null
        [IO.Compression.ZipFileExtensions]::ExtractToFile($archive.GetEntry($Tool.Entry), $Tool.Exe, $true)
      }
    }
    finally { $archive.Dispose() }
  }
  finally { Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue }
  if ((Get-FileHash -LiteralPath $Tool.Exe).Hash -ne $Tool.ExeSha256) { throw "$($Tool.Name) の実行ファイルの SHA-256 が一致しません。" }
  Write-Host "配置しました: $($Tool.Name)"
}

# リポジトリには LF で置いた text を、Windows の実行環境が読める改行と文字コードで書く。
# cmd.exe は CRLF と ASCII、Windows PowerShell 5.1 は日本語を含む script に BOM 付き UTF-8 が要る
function Install-Text([string]$From, [string]$To, [ValidateSet('CmdAscii', 'PowerShell', 'Utf8Lf')][string]$Kind) {
  Install-Content ([IO.File]::ReadAllText($From)) $To $Kind
}

function Install-Content([string]$text, [string]$To, [string]$Kind) {
  switch ($Kind) {
    'CmdAscii' { $bytes = [Text.Encoding]::ASCII.GetBytes(($text -replace "`r?`n", "`r`n")) }
    'PowerShell' { $bytes = [byte[]]([byte[]](0xEF, 0xBB, 0xBF) + [Text.UTF8Encoding]::new($false).GetBytes(($text -replace "`r?`n", "`r`n"))) }
    'Utf8Lf' { $bytes = [Text.UTF8Encoding]::new($false).GetBytes(($text -replace "`r`n", "`n")) }
  }
  if ((Test-Path -LiteralPath $To) -and (Get-FileHash -LiteralPath $To).Hash -eq [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData($bytes))) {
    Write-Host "変更なし: $To"
    return
  }
  if ($PSCmdlet.ShouldProcess($To, '書き込み')) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $To) | Out-Null
    [IO.File]::WriteAllBytes($To, $bytes)
    Write-Host "書き込みました: $To"
  }
}

function Install-ScriptTask {
  $source = Join-Path $repo 'ScriptTask.cs'
  $version = (Get-FileHash -LiteralPath $source).Hash
  if ((Test-Path -LiteralPath $runner) -and [Diagnostics.FileVersionInfo]::GetVersionInfo($runner).ProductVersion -eq $version) {
    Write-Host "変更なし: $runner"
    return
  }
  if (-not $PSCmdlet.ShouldProcess($runner, '自動実行用のプログラムを作成')) { return }

  # PowerShell 7.1 以降の Add-Type は WindowsApplication を作れない。
  $temp = Join-Path $root ([IO.Path]::GetRandomFileName() + '.exe')
  try {
    & "$env:windir\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -Command {
      param($source, $version, $temp)
      $ErrorActionPreference = 'Stop'
      $code = "[assembly: System.Reflection.AssemblyInformationalVersion(`"$version`")]`n" + [IO.File]::ReadAllText($source)
      Add-Type -TypeDefinition $code -OutputAssembly $temp -OutputType WindowsApplication
    } -Args $source, $version, $temp
    if ($LASTEXITCODE -ne 0) { throw "自動実行用のプログラムを作成できませんでした: $LASTEXITCODE" }
    [IO.File]::Move($temp, $runner, $true)
  }
  finally { [IO.File]::Delete($temp) }
}

function Register-NotesTask($Spec, $Trigger, $Settings) {
  $action = New-ScheduledTaskAction -Execute $Spec.Runner -Argument "`"$($Spec.Script)`""
  $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive
  $old = $registeredTasks[$Spec.Name]
  $previous = @($old.Actions | ForEach-Object { $_.Execute } | Where-Object { $_ -and $_ -ne $Spec.Runner })
  if ($PSCmdlet.ShouldProcess($Spec.Name, 'タスクの登録')) {
    Register-ScheduledTask -TaskName $Spec.Name -Description $Spec.Description -Action $action -Trigger $Trigger -Settings $Settings -Principal $principal -Force | Out-Null
    Write-Host "登録しました: タスク「$($Spec.Name)」"
    if ($previous) { Write-Host "  以前の実行先 $($previous -join ', ') の予定は置き換えました。" }
  }
}

# 設定で使わない役割のタスクは消さずに止める。履歴が残り、設定を戻して activate すれば登録し直す。
function Disable-NotesTask($Spec) {
  $task = $registeredTasks[$Spec.Name]
  if (-not $task -or $task.State -eq 'Disabled') { return }
  if ($PSCmdlet.ShouldProcess($Spec.Name, '設定で使わない役割のタスクを無効化')) {
    Disable-ScheduledTask -TaskPath '\' -TaskName $Spec.Name | Out-Null
    Write-Host "無効にしました: タスク「$($Spec.Name)」（設定で使わない役割。削除はしていません）"
  }
}

$sync = [bool]$settings.Drive
$backup = [bool]$settings.Repository
$syncSpec, $backupSpec = Get-NotesTaskSpecs $settings
$registeredTasks = Get-NotesRegisteredTasks
Assert-NotesInstallTarget $settings $registeredTasks -PrepareOnly:$PrepareOnly
if (-not $PrepareOnly) {
  foreach ($spec in $syncSpec, $backupSpec) {
    $task = $registeredTasks[$spec.Name]
    if (-not $task) { continue }
    if (-not (Test-NotesTaskOwned $spec $task.Actions)) { throw "同名の別のタスクを変更できません。タスク スケジューラで確認してください: $($spec.Name)" }
    if ($task.State -in 'Running','Queued') { throw "処理の終了を待ってから再実行してください: $($spec.Name)" }
  }
  $link = Join-Path ([Environment]::GetFolderPath('Desktop')) 'ノートを同期.lnk'
  $previousRoot = if ($registeredTasks[$syncSpec.Name]) { [IO.Path]::GetDirectoryName($registeredTasks[$syncSpec.Name].Actions[0].Execute) }
  if ($sync -and [IO.File]::Exists($link)) {
    $target = (New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath
    if (-not (Test-NotesShortcutOwned $target $root $previousRoot)) { throw "別の対象を開くショートカットは置き換えません: $link" }
  }
  $problems = @(Get-NotesVaultProblems -Vaults "$repo\vaults" -Notes $settings.Notes -Drive $settings.Drive)
  if ($problems) { throw "タスクを登録できません。`n$($problems -join "`n")" }
}

# 1. 道具。使わない役割の道具は置かず、以前に置いたものと同期状態は消さない。
foreach ($tool in Get-NotesTools $root) {
  if (($tool.Role -eq 'Sync' -and $sync) -or ($tool.Role -eq 'Backup' -and $backup)) { Install-Tool $tool }
}
# 実行中の予定が参照する設定を切り替える前に、保存先の読み出しも確認する。
if ($backup -and -not $PrepareOnly) { & "$repo\backup\check.ps1" -Config $Config }
Install-Content 'obsidian-scripts' "$root\.obsidian-scripts" 'Utf8Lf'
Install-Text "$repo\config.ps1" "$root\config.ps1" 'PowerShell'

# 2. 設定の写しと Unison の profile。動いているタスクの同期先と保存先を変えるので、
#    設定を変えたときは、確認を伴う activate でだけ書き換える。
$installed = "$root\notes.json"
$current = $null
if (Test-Path -LiteralPath $installed) {
  try { $current = Read-NotesConfig $installed } catch { $current = $null }
}
$existing = [IO.File]::Exists($installed) -or [IO.File]::Exists("$root\Sync\state\notes.prf") -or [IO.File]::Exists("$root\restic\backup.ps1")
$applyConfig = -not $PrepareOnly -or -not $existing -or ($current -and (Test-NotesConfigEqual $current $settings))
if ($applyConfig) {
  Install-Content ((ConvertTo-NotesConfigJson $settings) + "`n") $installed 'Utf8Lf'
}
else {
  Write-Warning "以前の配置と設定の一致を確認できないので、同期先と保存先は変えていません。古いタスクを無効にし、確認してから bash notes activate で反映してください。"
}

# 3. 同期（Unison）。state には前回の同期状態が残っているので、profile だけを書き換える
if ($sync) {
  Install-Text "$repo\sync\sync.cmd" "$root\Sync\sync.cmd" 'CmdAscii'
  Install-Text "$repo\sync\SyncNotes.cmd" "$root\Sync\SyncNotes.cmd" 'CmdAscii'
  if ($applyConfig) {
    Install-Content (Get-NotesSyncProfile $settings ([IO.File]::ReadAllText("$repo\sync\notes.prf"))) "$root\Sync\state\notes.prf" 'Utf8Lf'
  }
}

# 4. バックアップ（restic）。Vault の一覧は同期の有無に関わらず同期の規則から読む
if ($backup -and $applyConfig) {
  Install-Text "$repo\backup\restic.ps1" "$root\restic\restic.ps1" 'PowerShell'
  Install-Text "$repo\backup\backup.ps1" "$root\restic\backup.ps1" 'PowerShell'
  Install-Text "$repo\sync\notes.prf" "$root\restic\notes.prf" 'Utf8Lf'
}
$runner = Join-Path $root 'ScriptTask.exe'
if ($sync -or $backup) { Install-ScriptTask }

# 5. Clipper。同期先にあるノートにはミラーを使わない。
$dist = "$repo\clipper\dist"
if (Test-Path -LiteralPath "$dist\manifest.json") {
  if ($PSCmdlet.ShouldProcess("$root\Clipper\dist", 'Clipper の配置')) {
    $null = robocopy $dist "$root\Clipper\dist" /MIR /XJ /R:2 /W:1 /NJH /NJS /NFL /NDL /NP
    if ($LASTEXITCODE -ge 8) { throw "Clipper の配置に失敗しました（robocopy $LASTEXITCODE）。" }
    Write-Host "配置しました: $root\Clipper\dist（vivaldi://extensions で再読み込みする）"
  }
}
else {
  Write-Warning 'clipper/dist がないので Clipper は配置しません。WSL で bash notes prepare existing を実行してください。'
}
if ($PrepareOnly) { return }

# 6. この PC に割り当てた役割だけを登録する。
$user = "$env:USERDOMAIN\$env:USERNAME"
if ($sync) {
  Register-NotesTask $syncSpec `
    @(
      (New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 15)),
      (New-ScheduledTaskTrigger -AtLogOn -User $user)
    ) `
    (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew)
}
else { Disable-NotesTask $syncSpec }
if ($backup) {
  Register-NotesTask $backupSpec `
    (New-ScheduledTaskTrigger -Daily -At '21:00') `
    (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 2))
}
else { Disable-NotesTask $backupSpec }

# 7. デスクトップの「ノートを同期」。同期しない PC では、以前に作ったものだけを消す。
if (-not $sync) {
  if ([IO.File]::Exists($link)) {
    $target = (New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath
    if (-not (Test-NotesShortcutOwned $target $root $previousRoot)) { Write-Warning "$link は別の対象（$target）を開くので残しました。" }
    elseif ($PSCmdlet.ShouldProcess($link, '設定で使わない同期のショートカットを削除')) {
      [IO.File]::Delete($link)
      Write-Host "削除しました: $link"
    }
  }
  if (-not $backup) { Write-Host 'この PC では同期もバックアップも使いません。ノートは手元にだけあります。' }
}
elseif ($PSCmdlet.ShouldProcess($link, 'ショートカットの作成')) {
  $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
  $shortcut.TargetPath = "$root\Sync\SyncNotes.cmd"
  $shortcut.WorkingDirectory = "$root\Sync"
  $shortcut.Description = 'ノートの手動同期'
  $obsidian = "$env:LOCALAPPDATA\Programs\Obsidian\Obsidian.exe"
  if (Test-Path -LiteralPath $obsidian) { $shortcut.IconLocation = "$obsidian,0" }
  $shortcut.Save()
  Write-Host "作成しました: $link"
}
