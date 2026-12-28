#Requires -Version 7
param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
$local = "$Root\Notes"
$drive = "$Root\ドライブ"
$sync = "$Root\Tools\Sync"
# 実機のパスをすべて一時領域に置き換えた専用 profile。同期の規則は配備したものを使う。
$rules = Get-Content -LiteralPath "$sync\state\notes.prf" | Where-Object { $_ -notmatch '^(root|logfile)\s*=' }
@("root = $local", "root = $drive", "logfile = $Root\sync.log") + $rules | Set-Content -LiteralPath "$sync\state\notes.prf" -Encoding utf8NoBOM
# 初回同期では、本文が同じでも更新時刻が違えば Unison は属性の競合を報告する。
Copy-Item -LiteralPath "$local\書庫\ノート.md" -Destination "$drive\書庫\ノート.md" -Force
Set-Content -LiteralPath "$local\記事\記事.md" -Value '新しい記事'
Set-Content -LiteralPath "$drive\言葉\言葉.md" -Value '新しい言葉'
Set-Content -LiteralPath "$local\学習\.obsidian\workspace.json" -Value '{}'
& "$sync\sync.cmd"
if ($LASTEXITCODE -ne 0 -or (Get-Content "$drive\記事\記事.md") -ne '新しい記事' -or (Get-Content "$local\言葉\言葉.md") -ne '新しい言葉') { throw '双方向の同期に失敗しました。' }
if ((Test-Path "$drive\学習\.obsidian\workspace.json") -or (Get-Content -Raw "$drive\書庫\.obsidian\plugins\book-props\data.json") -notmatch 'device-only') { throw '端末専用の設定が同期されました。' }
Set-Content -LiteralPath "$local\書庫\ノート.md" -Value 'PC での変更'
Set-Content -LiteralPath "$drive\書庫\ノート.md" -Value '別端末の書き込み'
& "$sync\sync.cmd" *> "$Root\conflict.log"
if ($LASTEXITCODE -ne 1 -or (Get-Content "$local\書庫\ノート.md") -ne 'PC での変更' -or (Get-Content "$drive\書庫\ノート.md") -ne '別端末の書き込み') {
  throw '競合したノートを残さずに同期しました。'
}
Copy-Item -LiteralPath "$local\書庫\ノート.md" -Destination "$drive\書庫\ノート.md" -Force
Move-Item -LiteralPath "$drive\記事" -Destination "$Root\退避"
& "$sync\sync.cmd" *> "$Root\mountpoint.log"
if ($LASTEXITCODE -eq 0 -or (Test-Path "$drive\記事") -or (Get-Content "$local\記事\記事.md") -ne '新しい記事') { throw '片側の Vault がないのに同期しました。' }
