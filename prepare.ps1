#Requires -Version 7
# タスクの登録は、復元した内容を本人が確認した後に install.ps1 で行う。
[CmdletBinding(SupportsShouldProcess)]
param(
  [Parameter(Mandatory)][ValidateSet('Drive', 'Restic', 'Existing')][string]$Source,
  [Parameter(Mandatory)][string]$Config,
  [switch]$Preflight
)
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
$repo = $PSScriptRoot
. "$repo\backup\restic.ps1"
$layout = Read-NotesConfig $Config
$Notes = $layout.Notes
$Tools = $layout.Tools
$Repository = $layout.Repository
Assert-NotesSource $layout $Source
if ($Source -eq 'Existing') {
  if (-not (Test-Path -LiteralPath $Notes -PathType Container)) { throw "既存の Vault がありません: $Notes" }
} else {
  if (Test-Path -LiteralPath $Notes) { throw "$Notes は既にあります。復元せずに更新するには existing を指定してください。" }
}
$dpapiPath = "$Tools\restic\password.dpapi"
$needsPassword = $Repository -and -not (Test-Path -LiteralPath $dpapiPath -PathType Leaf)
if ($Preflight) {
  # WSL がビルドと秘密の読み出しの前に呼ぶ。標準出力は password の 1 行か空。
  if ($needsPassword) { 'password' }
  return
}
$null = & "$repo\vaults\check.ps1"
if ($Source -ne 'Existing') { Assert-RecoveryTasksDisabled $layout $Notes }
if (-not $WhatIfPreference -and -not (Test-Path -LiteralPath "$repo\clipper\dist\manifest.json")) {
  throw 'Notes Clipper を先にビルドしてください。WSL から bash notes prepare を使えます。'
}
if ($needsPassword -and $PSCmdlet.ShouldProcess($dpapiPath, '標準入力のパスワードを DPAPI で保存')) {
  if (-not [Console]::IsInputRedirected) { throw 'パスワードを標準入力から渡してください。' }
  . "$repo\diagnostics\checks.ps1"
  Assert-NotesInstallTarget $layout (Get-NotesRegisteredTasks) -PrepareOnly
  & "$repo\backup\set-password.ps1" -Path $dpapiPath
}
& "$repo\install.ps1" -PrepareOnly -Config $Config -WhatIf:$WhatIfPreference
if ($Source -ne 'Existing') {
  if ($WhatIfPreference -and $Source -eq 'Restic' -and ($needsPassword -or -not (Test-Path -LiteralPath "$Tools\restic\restic.exe"))) {
    Write-Host "予定: restic と鍵の配置後に $Repository の最新の notes を検査して $Notes に復元"
  } else {
    & "$repo\backup\restore.ps1" -Source $Source -Config $Config -WhatIf:$WhatIfPreference
  }
  if ($WhatIfPreference) {
    Write-Host "予定: 復元後に $Notes の不足した設定を補い、書庫と同じ版の Book Props 拡張を $Tools\BookProps\chrome に配置"
    return
  }
}
& "$repo\vaults\restore.ps1" -Notes $Notes -WhatIf:$WhatIfPreference
& "$repo\book-props.ps1" -Notes $Notes -Tools $Tools -WhatIf:$WhatIfPreference
if (-not $WhatIfPreference) {
  Write-Host '準備できました。タスクの登録状態は変えていません。ノートと復習履歴を確認してから bash notes activate を実行してください。'
}
