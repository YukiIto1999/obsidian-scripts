#Requires -Version 7
<#
.SYNOPSIS
  このリポジトリの同期とバックアップの仕組みを D:\NotesTools へ配置し、タスクとショートカットを登録する。

.DESCRIPTION
  -PrepareOnly で道具だけを配置する。登録前に両側の Vault とバックアップの読み出しを確認する。
  Unison の同期状態と restic のパスワードには触れない。-WhatIf で変更内容を表示する。
#>
[CmdletBinding(SupportsShouldProcess)]
param(
  [switch]$PrepareOnly,
  [ValidateNotNullOrEmpty()][string]$Root = 'D:\NotesTools'
)
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
if (-not $PrepareOnly -and $Root -ne 'D:\NotesTools') {
  throw '配置先の指定は -PrepareOnly のときだけ使えます。'
}
Add-Type -AssemblyName System.IO.Compression.FileSystem

$repo = $PSScriptRoot
. "$repo\tools.ps1"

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
  $text = [IO.File]::ReadAllText($From)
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

function Register-NotesTask([string]$Name, [string]$Description, [string]$ScriptPath, $Trigger, $Settings) {
  $action = New-ScheduledTaskAction -Execute $runner -Argument "`"$ScriptPath`""
  $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive
  if ($PSCmdlet.ShouldProcess($Name, 'タスクの登録')) {
    Register-ScheduledTask -TaskName $Name -Description $Description -Action $Action -Trigger $Trigger -Settings $Settings -Principal $principal -Force | Out-Null
    Write-Host "登録しました: タスク「$Name」"
  }
}

if (-not $PrepareOnly) {
  . "$repo\diagnostics\checks.ps1"
  $problems = @(Get-NotesVaultProblems -Vaults "$repo\vaults" -Notes 'D:\Notes' -Drive 'G:\マイドライブ\Vault')
  if ($problems) { throw "同期を登録できません。`n$($problems -join "`n")" }
}

# 1. 道具
foreach ($tool in Get-NotesTools $root) { Install-Tool $tool }

# 2. 同期（Unison）。state には前回の同期状態が残っているので、profile だけを書き換える
Install-Text "$repo\sync\sync.cmd" "$root\Sync\sync.cmd" 'CmdAscii'
Install-Text "$repo\sync\SyncNotes.cmd" "$root\Sync\SyncNotes.cmd" 'CmdAscii'
Install-Text "$repo\sync\notes.prf" "$root\Sync\state\notes.prf" 'Utf8Lf'

# 3. バックアップ（restic）
Install-Text "$repo\backup\restic.ps1" "$root\restic\restic.ps1" 'PowerShell'
Install-Text "$repo\backup\backup.ps1" "$root\restic\backup.ps1" 'PowerShell'
$runner = Join-Path $root 'ScriptTask.exe'
Install-ScriptTask

# 4. Clipper。同期先にあるノートにはミラーを使わない。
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

# 5. 資格情報と保存先を読み取れない PC ではタスクを一つも登録しない。
& "$repo\backup\check.ps1"
$user = "$env:USERDOMAIN\$env:USERNAME"
Register-NotesTask 'Notes Vault 同期' 'D:\Notes の Vault を Google ドライブの Vault と同期' "$root\Sync\sync.cmd" `
  @(
    (New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 15)),
    (New-ScheduledTaskTrigger -AtLogOn -User $user)
  ) `
  (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew)
Register-NotesTask 'Notes restic バックアップ' 'D:\Notes を E:\NotesBackups\restic-notes へ暗号化して世代保存' "$root\restic\backup.ps1" `
  (New-ScheduledTaskTrigger -Daily -At '21:00') `
  (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 2))

# 6. デスクトップの「ノートを同期」
$link = Join-Path ([Environment]::GetFolderPath('Desktop')) 'ノートを同期.lnk'
if ($PSCmdlet.ShouldProcess($link, 'ショートカットの作成')) {
  $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut($link)
  $shortcut.TargetPath = "$root\Sync\SyncNotes.cmd"
  $shortcut.WorkingDirectory = "$root\Sync"
  $shortcut.Description = 'ノートの手動同期'
  $obsidian = "$env:LOCALAPPDATA\Programs\Obsidian\Obsidian.exe"
  if (Test-Path -LiteralPath $obsidian) { $shortcut.IconLocation = "$obsidian,0" }
  $shortcut.Save()
  Write-Host "作成しました: $link"
}
