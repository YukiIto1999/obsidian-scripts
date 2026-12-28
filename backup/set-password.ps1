#Requires -Version 7
<#
.SYNOPSIS
  restic のパスワードを標準入力から読み、この Windows ユーザーの DPAPI で暗号化して保存する。

.DESCRIPTION
  値の正本は dotfiles-wsl の sops の notes/restic_password で、WSL では
  /run/secrets/notes/restic_password に配備されている。値を画面とコマンド引数に出さないよう、
  WSL から標準入力で渡す。

    pwsh.exe -NoProfile -File backup/set-password.ps1 -Config <設定ファイル> < /run/secrets/notes/restic_password

  -Config では、設定の tools の restic\password.dpapi に保存する。
#>
[CmdletBinding(DefaultParameterSetName = 'Config')]
param(
  [Parameter(Mandatory, ParameterSetName = 'Config')][string]$Config,
  [Parameter(Mandatory, ParameterSetName = 'Path')][string]$Path,
  [switch]$Replace
)
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'Windows の PowerShell 7 で実行してください。' }
if (-not [Console]::IsInputRedirected) { throw '標準入力からパスワードを渡してください。' }
. "$PSScriptRoot\restic.ps1"
if ($Config) {
  $settings = Read-NotesConfig $Config
  if (-not $settings.Repository) { throw '設定の repository が null なので、この PC ではバックアップのパスワードを使いません。' }
  $Path = "$($settings.Tools)\restic\password.dpapi"
}
$Path = Get-LocalPath $Path
if (-not $Replace -and (Test-Path -LiteralPath $Path)) { throw "登録済みです。入れ替える場合のみ -Replace を指定してください: $Path" }

$plain = [Console]::In.ReadToEnd().TrimEnd("`r", "`n")
if (-not $plain -or $plain -match '[\r\n]') { throw '標準入力にはパスワードを 1 行だけ渡してください。' }
$secure = ConvertTo-SecureString -String $plain -AsPlainText -Force
$plain = $null
try { $encrypted = ConvertFrom-SecureString -SecureString $secure }
finally { $secure.Dispose() }

$parent = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Path))
Assert-NoLink $parent.FullName
$temp = Join-Path $parent.FullName ([IO.Path]::GetRandomFileName())
$stream = [IO.File]::Open($temp, 'CreateNew', 'Write', 'None')
try {
  try {
    $bytes = [Text.Encoding]::ASCII.GetBytes($encrypted)
    $stream.Write($bytes, 0, $bytes.Length)
  }
  finally { $stream.Dispose() }
  [IO.File]::Move($temp, $Path, $Replace.IsPresent)
}
finally { [IO.File]::Delete($temp) }
"保存しました: $Path"
