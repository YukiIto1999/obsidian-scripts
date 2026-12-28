#Requires -Version 7
<#
.SYNOPSIS
  設定の drive か repository の最新の世代から、存在しないフォルダーへ Vault を復元する。
.PARAMETER Notes
  復元先。省略すると設定の notes。一部だけを取り出すときは、未作成の別のフォルダーを指定する。
#>
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'None')]
param(
  [Parameter(Mandatory)][string]$Config,
  [ValidateSet('Drive', 'Restic')][string]$Source,
  [string]$Notes
)
$ErrorActionPreference = 'Stop'
if (-not $Source) { throw '-Source Drive または -Source Restic を指定してください。' }
. "$PSScriptRoot\restic.ps1"

$layout = Read-NotesConfig $Config
$Drive = $layout.Drive
$Tools = $layout.Tools
$Repository = $layout.Repository
Assert-NotesSource $layout $Source
$Notes = Get-LocalPath $(if ($Notes) { $Notes } else { $layout.Notes })
Assert-RecoveryTasksDisabled $layout $Notes
$parent = [IO.Directory]::GetParent($Notes)
Assert-NoLink $parent.FullName
if ((Test-Path -LiteralPath $Notes) -or [IO.DriveInfo]::new($parent.Root.FullName).DriveType -eq 'Network') {
  throw "復元先にはローカルの未作成のフォルダーを指定してください: $Notes"
}
# 設定の notes そのものへの復元は許し、その中や、ほかの作業場所と重なる場所には書かない。
foreach ($root in $Drive, $Tools, $Repository, $layout.Notes) {
  if ($root -and $Notes -ne $layout.Notes -and ((Test-NotesPathWithin $Notes $root) -or (Test-NotesPathWithin $root $Notes))) {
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
  $snapshot = Get-NotesSnapshot $Tools $Repository $rules.Vaults
  $from = "$($snapshot.Id):$($snapshot.Tree)"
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
    Assert-RecoveryTasksDisabled $layout $Notes
    [IO.Directory]::Move($stage.FullName, $Notes)
    $stage = $null
    "復元しました: $from → $Notes"
  }
}
finally {
  if ($stage) { Remove-Item -LiteralPath $stage.FullName -Force -Recurse }
}
