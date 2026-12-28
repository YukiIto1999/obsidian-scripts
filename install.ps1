#Requires -Version 7
<#
.SYNOPSIS
  このリポジトリの同期とバックアップの仕組みを D:\NotesTools へ配置し、タスクとショートカットを登録する。

.DESCRIPTION
  何度実行してもよい。内容が同じ file は書き換えない。
  Unison の同期状態（D:\NotesTools\Sync\state の archive とログ）と、restic のパスワード file には触れない。
  -WhatIf を付けると、変更する内容だけを表示する。
#>
[CmdletBinding(SupportsShouldProcess)]
param()
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$repo = $PSScriptRoot
$root = 'D:\NotesTools'
$user = "$env:USERDOMAIN\$env:USERNAME"

# 道具は版と SHA-256 を固定し、公式の配布物から取る。版を上げるときはこの表を書き換える
$tools = @(
  @{
    Name      = 'Unison 2.54.0'
    Url       = 'https://github.com/bcpierce00/unison/releases/download/v2.54.0/unison-2.54.0-windows-x86_64.zip'
    ZipSha256 = '8E0C9070824DC7E3F207D54C8AFDEC1AF55AC26AF2740D0D5D7B6E00C44D5FAB'
    Exe       = "$root\Sync\unison\bin\unison.exe"
    ExeSha256 = '35C50719ABA21B57AB6A0110A4038C9D5C019EEA24D7F024AF59F1E4D6C1059D'
    # 同期は文字の UI だけを使うが、unison.exe は同じ bin の DLL を読むので bin を丸ごと置く
    Entry     = 'unison-2.54.0-windows-x86_64/bin/'
  }
  @{
    Name      = 'restic 0.19.1'
    Url       = 'https://github.com/restic/restic/releases/download/v0.19.1/restic_0.19.1_windows_amd64.zip'
    ZipSha256 = 'DA948AD707ED690426473AABA2046CD61F8F90F6F0E7DAB6BE0D5796531DE67D'
    Exe       = "$root\restic\restic.exe"
    ExeSha256 = 'B0DD1FD21EEA5D8FE1325F55F7118213C21F36DE8A261E04C0624A5AB9FD7830'
    Entry     = 'restic_0.19.1_windows_amd64.exe'
  }
)

function Install-Tool([hashtable]$Tool) {
  if ((Test-Path -LiteralPath $Tool.Exe) -and (Get-FileHash -LiteralPath $Tool.Exe).Hash -eq $Tool.ExeSha256) {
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

# 1. 道具
foreach ($tool in $tools) { Install-Tool $tool }

# 2. 同期（Unison）。state には前回の同期状態が残っているので、profile だけを書き換える
Install-Text "$repo\sync\sync.cmd" "$root\Sync\sync.cmd" 'CmdAscii'
Install-Text "$repo\sync\SyncNotes.cmd" "$root\Sync\SyncNotes.cmd" 'CmdAscii'
Install-Text "$repo\sync\notes.prf" "$root\Sync\state\notes.prf" 'Utf8Lf'

# 3. バックアップ（restic）
Install-Text "$repo\backup\backup.ps1" "$root\restic\backup.ps1" 'PowerShell'
if (-not (Test-Path -LiteralPath "$root\restic\password.dpapi")) {
  Write-Warning "restic のパスワード file がありません。backup/README.md の手順で $root\restic\password.dpapi を作ってください。"
}

# 4. タスク。スクリプトの種類にかかわらず、最初からコンソールを開かない。
$runner = Join-Path $root 'ScriptTask.exe'
Install-ScriptTask
Register-NotesTask 'Notes Vault 同期' 'D:\Notes の Vault を Google ドライブの Vault と同期' "$root\Sync\sync.cmd" `
  @(
    (New-ScheduledTaskTrigger -Once -At (Get-Date).Date -RepetitionInterval (New-TimeSpan -Minutes 15)),
    (New-ScheduledTaskTrigger -AtLogOn -User $user)
  ) `
  (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew)
Register-NotesTask 'Notes restic バックアップ' 'D:\Notes を E:\NotesBackups\restic-notes へ暗号化して世代保存' "$root\restic\backup.ps1" `
  (New-ScheduledTaskTrigger -Daily -At '21:00') `
  (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 2))

# 5. デスクトップの「ノートを同期」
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

# 6. Clipper。ビルドしてある場合だけ、Vivaldi が読み込むフォルダへ写す
$dist = "$repo\clipper\dist"
if (Test-Path -LiteralPath "$dist\manifest.json") {
  if ($PSCmdlet.ShouldProcess("$root\Clipper\dist", 'Clipper の配置')) {
    $null = robocopy $dist "$root\Clipper\dist" /MIR /NJH /NJS /NFL /NDL /NP
    if ($LASTEXITCODE -ge 8) { throw "Clipper の配置に失敗しました（robocopy $LASTEXITCODE）。" }
    Write-Host "配置しました: $root\Clipper\dist（vivaldi://extensions で再読み込みする）"
  }
}
else {
  Write-Host 'clipper/dist が無いので Clipper は配置しません（ビルドの手順は clipper/NOTES_CLIPPER.md）。'
}
