#Requires -Version 7
<#
.SYNOPSIS
  restic のパスワードを標準入力から読み、この Windows ユーザーの DPAPI で暗号化して保存する。

.DESCRIPTION
  値の正本は dotfiles-wsl の sops の notes/restic_password で、WSL では
  /run/secrets/notes/restic_password に配備されている。値を画面とコマンド引数に出さないよう、
  WSL から標準入力で渡す。

    cat /run/secrets/notes/restic_password | pwsh.exe -NoProfile -File backup/set-password.ps1
#>
param(
  [string]$Path = 'D:\NotesTools\restic\password.dpapi'
)
$ErrorActionPreference = 'Stop'

$plain = [Console]::In.ReadToEnd().TrimEnd("`r", "`n")
if (-not $plain) { throw '標準入力からパスワードを読めませんでした。' }

$secure = ConvertTo-SecureString -String $plain -AsPlainText -Force
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Path) | Out-Null
ConvertFrom-SecureString -SecureString $secure | Set-Content -LiteralPath $Path -Encoding ascii
"保存しました: $Path"
