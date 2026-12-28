#Requires -Version 7
param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
$local = "$Root\Notes"
$drive = "$Root\ドライブ"
$sync = "$Root\Tools\Sync"
# 配置した profile をそのまま使う。実行前に一時領域以外のパスがないことを検査する。
$profileLines = Get-Content -LiteralPath "$sync\state\notes.prf" | Where-Object { $_ -match '^(root|logfile)\s*=' }
$expected = @("root = $local", "root = $drive", "logfile = $sync\state\notes.log") -replace '\\', '/'
if (Compare-Object $expected $profileLines -CaseSensitive) { throw '同期先かログの場所が一時領域ではありません。' }
# 初回同期では、本文が同じでも更新時刻が違えば Unison は属性の競合を報告する。
Copy-Item -LiteralPath "$local\書庫\ノート.md" -Destination "$drive\書庫\ノート.md" -Force
Set-Content -LiteralPath "$local\記事\記事.md" -Value '新しい記事'
Set-Content -LiteralPath "$drive\言葉\言葉.md" -Value '新しい言葉'
Set-Content -LiteralPath "$local\学習\.obsidian\workspace.json" -Value '{}'
& "$sync\sync.cmd"
if ($LASTEXITCODE -ne 0 -or (Get-Content "$drive\記事\記事.md") -ne '新しい記事' -or (Get-Content "$local\言葉\言葉.md") -ne '新しい言葉') { throw '双方向の同期に失敗しました。' }
if ((Test-Path "$drive\学習\.obsidian\workspace.json") -or (Get-Content -Raw "$drive\書庫\.obsidian\plugins\book-props\data.json") -notmatch 'device-only') { throw '端末専用の設定が同期されました。' }
# 同期先の置換を阻んで転送失敗を起こす。最初の失敗時に元のノートを再編集し、ロックを解く。
$article = "$drive\記事\記事.md"
Set-Content -LiteralPath "$local\記事\記事.md" -Value '更新中'
$lock = [IO.File]::Open($article, 'Open', 'Read', 'ReadWrite')
try {
  & "$sync\sync.cmd" 2>&1 | ForEach-Object {
    if ($lock -and "$_" -match '^Failed \[') {
      Set-Content -LiteralPath "$local\記事\記事.md" -Value '編集後の最新版'
      $lock.Dispose()
      $lock = $null
    }
  }
  if ($LASTEXITCODE -ne 0 -or (Get-Content -LiteralPath $article) -ne '編集後の最新版') { throw '転送に失敗したノートの最新版を再送できませんでした。' }
} finally { if ($lock) { $lock.Dispose() } }
Set-Content -LiteralPath "$local\書庫\ノート.md" -Value 'PC での変更'
Set-Content -LiteralPath "$drive\書庫\ノート.md" -Value '別端末の書き込み'
& "$sync\sync.cmd" *> "$Root\conflict.log"
if ($LASTEXITCODE -ne 1 -or (Get-Content "$local\書庫\ノート.md") -ne 'PC での変更' -or (Get-Content "$drive\書庫\ノート.md") -ne '別端末の書き込み') {
  throw '競合したノートを残さずに同期しました。'
}
Copy-Item -LiteralPath "$local\書庫\ノート.md" -Destination "$drive\書庫\ノート.md" -Force
Move-Item -LiteralPath "$drive\記事" -Destination "$Root\退避"
& "$sync\sync.cmd" *> "$Root\mountpoint.log"
if ($LASTEXITCODE -eq 0 -or (Test-Path "$drive\記事") -or (Get-Content "$local\記事\記事.md") -ne '編集後の最新版') { throw '片側の Vault がないのに同期しました。' }
