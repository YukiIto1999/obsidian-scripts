#Requires -Version 7
<#
.SYNOPSIS
  Google ドライブか restic の最新の世代から、存在しないフォルダーへ Vault を復元する。
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'None')]
param(
  [ValidateSet('Drive', 'Restic')][string]$Source,
  [string]$Notes = 'D:\Notes',
  [string]$Drive = 'G:\マイドライブ\Vault',
  [string]$Tools = 'D:\NotesTools',
  [string]$Repository = 'E:\NotesBackups\restic-notes'
)
$ErrorActionPreference = 'Stop'
if (-not $Source) { throw '-Source Drive または -Source Restic を指定してください。' }
. "$PSScriptRoot\restic.ps1"

$Notes = Get-LocalPath $Notes
Assert-RecoveryTasksDisabled $Notes
$parent = [IO.Directory]::GetParent($Notes)
Assert-NoLink $parent.FullName
if ((Test-Path -LiteralPath $Notes) -or [IO.DriveInfo]::new($parent.Root.FullName).DriveType -eq 'Network') {
  throw "復元先にはローカルの未作成のフォルダーを指定してください: $Notes"
}
$Drive = Get-LocalPath $Drive
$Tools = Get-LocalPath $Tools
$Repository = Get-LocalPath $Repository
if ($Notes -eq 'D:\Notes' -and ($Drive -ne 'G:\マイドライブ\Vault' -or $Tools -ne 'D:\NotesTools' -or $Repository -ne 'E:\NotesBackups\restic-notes')) {
  throw '復元元を変更するときは、-Notes で本番以外の復元先を指定してください。'
}
foreach ($root in $Drive, $Tools, $Repository, 'G:\マイドライブ\Vault', 'D:\NotesTools', 'E:\NotesBackups\restic-notes', 'D:\Notes') {
  if ($Notes.StartsWith("$root\", [StringComparison]::OrdinalIgnoreCase) -or ($Notes -eq $root -and $root -ne 'D:\Notes')) {
    throw "復元先が既存の作業場所と重なります: $Notes"
  }
}

$rules = Get-NotesProfile
$vaults = [Collections.Generic.List[string]]::new()
$settings = @{}
$content = @{}

# リンクをたどらずに調べる。Drive の実行時だけ、検査と同じ走査でファイルを写す。
function Read-NotesTree([IO.DirectoryInfo]$Directory, [string]$Relative, [string]$Target) {
  :entry foreach ($item in $Directory.EnumerateFileSystemInfos()) {
    if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "リンクを復元できません: $($item.FullName)" }
    $name = $item.Name
    $path = if ($Relative) { "$Relative/$name" } else { $name }
    if ($Source -eq 'Drive') {
      foreach ($mask in $rules.Name) { if ($name -like $mask) { continue entry } }
      foreach ($mask in $rules.Path) { if ($path -like $mask) { continue entry } }
    }
    $dest = if ($Target) { [IO.Path]::Combine($Target, $name) }
    if ($item -is [IO.DirectoryInfo]) {
      if (-not $Relative) { $vaults.Add($name) }
      if ($path -match '^([^/]+)/\.obsidian$') { $settings[$Matches[1]] = $true }
      if ($dest) { [void][IO.Directory]::CreateDirectory($dest) }
      Read-NotesTree $item $path $dest
    }
    else {
      if ($path -match '^([^/]+)/(?!\.obsidian/|\.trash/).+\.md$') { $content[$Matches[1]] = $true }
      if ($dest) { [IO.File]::Copy($item.FullName, $dest) }
    }
  }
}

if ($Source -eq 'Drive') {
  Assert-NoLink $Drive
  $from = $Drive
}
else {
  $id = Get-NotesSnapshot $Tools $Repository $rules.Vaults
  $from = "${id}:/D/Notes"
}

$run = $PSCmdlet.ShouldProcess($Notes, "$from からの復元")
$stage = $null
$target = ''
try {
  if ($run) {
    $stage = New-Item -ItemType Directory -Path (Join-Path $parent.FullName ".notes-restore-$([guid]::NewGuid())")
    $target = $stage.FullName
  }
  if ($Source -eq 'Drive') {
    Read-NotesTree ([IO.DirectoryInfo]::new($Drive)) '' $target
  }
  else {
    if (-not $run) { return }
    $null = Invoke-NotesRestic $Tools $Repository @('restore', $from, '--target', $stage.FullName, '--verify', '--no-lock', '--no-cache')
    Read-NotesTree $stage '' ''
  }
  Assert-VaultSet $rules.Vaults $vaults
  foreach ($vault in $rules.Vaults) {
    if (-not $settings[$vault] -or -not $content[$vault]) { throw "Vault に .obsidian またはノートがありません: $vault" }
  }
  if ($run) {
    # 移動までの間に復元先が作られても、上書きも入れ子も起こさず失敗する。
    Assert-RecoveryTasksDisabled $Notes
    [IO.Directory]::Move($stage.FullName, $Notes)
    $stage = $null
    "復元しました: $from → $Notes"
  }
}
finally {
  if ($stage) { Remove-Item -LiteralPath $stage.FullName -Force -Recurse }
}
