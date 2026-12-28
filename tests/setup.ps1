#Requires -Version 7
param([Parameter(Mandatory)][string]$Root)
$ErrorActionPreference = 'Stop'
$repo = Split-Path $PSScriptRoot
$notes = "$Root\Notes"
$drive = "$Root\ドライブ"
$tools = "$Root\Tools"
$book = "$drive\書庫\.obsidian\plugins\book-props"
foreach ($vault in Get-ChildItem -LiteralPath "$repo\vaults" -Directory) {
  $name = $vault.Name
  $null = New-Item -ItemType Directory "$drive\$name\.obsidian"
  Set-Content -LiteralPath "$drive\$name\ノート.md" -Value "復元元: $name"
}
$null = New-Item -ItemType Directory $book
Copy-Item -LiteralPath "$repo\vaults\書庫\plugins\book-props\manifest.json" -Destination $book
$version = (Get-Content -Raw -LiteralPath "$book\manifest.json" | ConvertFrom-Json).version
Invoke-WebRequest "https://github.com/YukiIto1999/book-props/releases/download/$version/main.js" -OutFile "$book\main.js"
Set-Content -LiteralPath "$book\data.json" -Value '{"grant":"device-only"}'
$config = "$Root\notes.json"
$layout = @{ notes = $notes; tools = $tools; drive = $drive; repository = "$Root\保存先" }
$layout | ConvertTo-Json | Set-Content -LiteralPath $config
$argsSetup = @('-NoProfile','-NonInteractive','-ExecutionPolicy','Bypass','-File',"$repo\prepare.ps1",'-Config',$config)
$pwsh = "$PSHOME\pwsh.exe"
& $pwsh @argsSetup -Source Drive -WhatIf
if ($LASTEXITCODE -ne 0 -or (Test-Path $notes) -or (Test-Path $tools)) { throw 'プレビューで配置が発生したか、プレビューに失敗しました。' }
$secret = [guid]::NewGuid().ToString()
$result = $secret | & $pwsh @argsSetup -Source Drive 2>&1
if (($result -join "`n").Contains($secret)) { throw '標準入力の値が出力されました。' }
if ($LASTEXITCODE -ne 0) { throw "新規導入に失敗: $result" }
if ((Get-Content -LiteralPath "$notes\書庫\ノート.md") -ne '復元元: 書庫') { throw 'ノートが戻っていません。' }
if (Test-Path -LiteralPath "$tools\BookProps") { throw 'ストア版の利用に手動版まで配置しました。' }
& "$repo\book-props.ps1" -Notes $notes -Tools $tools
if ((Get-Content -LiteralPath "$tools\BookProps\chrome\manifest.json" -Raw | ConvertFrom-Json).version -ne $version) { throw '拡張と書庫の版が異なります。' }
if ((Get-FileHash "$repo\clipper\dist\popup.js").Hash -ne (Get-FileHash "$tools\Clipper\dist\popup.js").Hash) { throw 'ビルドした拡張が配置されていません。' }
if ((Get-Content -Raw -LiteralPath "$notes\書庫\.obsidian\plugins\book-props\data.json").Contains('device-only')) { throw '端末の設定まで復元されました。' }
$key = (Get-FileHash "$tools\restic\password.dpapi").Hash
Set-Content -LiteralPath "$notes\書庫\ノート.md" -Value '編集後'
Set-Content -LiteralPath "$tools\Sync\state\ar-test" -Value '前回の同期'
$out = & $pwsh @argsSetup -Source Drive 2> "$Root\conflict.txt"
if ($LASTEXITCODE -eq 0 -or $out -or (Get-Content -Raw -LiteralPath "$Root\conflict.txt") -notmatch '既に') { throw '既存のノートへの復元を拒否できませんでした。' }
& $pwsh @argsSetup -Source Existing
if ($LASTEXITCODE -ne 0 -or (Get-Content "$notes\書庫\ノート.md") -ne '編集後' -or
    (Get-FileHash "$tools\restic\password.dpapi").Hash -ne $key -or (Get-Content "$tools\Sync\state\ar-test") -ne '前回の同期') {
  throw '再配置でノート、鍵、同期状態のいずれかが変わりました。'
}
# 新しい同期専用の配置には restic も鍵も要らない。ダウンロード済みの Unison だけ流用する。
$layout.tools = "$Root\同期専用"
$layout.repository = $null
$layout | ConvertTo-Json | Set-Content -LiteralPath $config
$null = New-Item -ItemType Directory "$($layout.tools)\Sync"
Copy-Item -LiteralPath "$tools\Sync\unison" -Destination "$($layout.tools)\Sync" -Recurse
& $pwsh @argsSetup -Source Existing
if ($LASTEXITCODE -or (Test-Path -LiteralPath "$($layout.tools)\restic") -or
    -not (Test-Path -LiteralPath "$($layout.tools)\Sync\state\notes.prf")) { throw '同期専用の配置に失敗しました。' }
# 配置先の変更は prepare だけでは反映しない。
. "$repo\config.ps1"
. "$repo\diagnostics\checks.ps1"
$syncTask = (Get-NotesTaskSpecs $layout)[0]
$task = @{ State = 'Ready'; Actions = @(@{ Execute = $syncTask.Runner; Arguments = "`"$($syncTask.Script)`"" }) }
$tasks = @{ $syncTask.Name = $task }
foreach ($target in $layout.drive, "$Root\別の同期先") {
  $desired = $layout.Clone()
  $desired.drive = $target
  $blocked = $false
  try { Assert-NotesInstallTarget $desired $tasks -PrepareOnly } catch { $blocked = $_.Exception.Message -match '無効' }
  if (-not $blocked) { throw "同期タスクが有効な配置を更新しようとしました: $target" }
}
$layout.drive = "$Root\新しい同期先"
$layout | ConvertTo-Json | Set-Content -LiteralPath $config
& "$repo\install.ps1" -PrepareOnly -Config $config
if ((Get-Content "$($layout.tools)\notes.json" -Raw | ConvertFrom-Json).drive -ne $drive -or
    (Get-Content "$($layout.tools)\Sync\state\notes.prf" -Raw) -match '新しい同期先') { throw '登録前に同期先を変更しました。' }
# 実行ファイルのハッシュが正しくても、隣の DLL がなければ起動できない。
. "$repo\tools.ps1"
$unison = Get-NotesTools $layout.tools | Where-Object { $_.Role -eq 'Sync' }
if (-not (Test-NotesToolInstalled $unison)) { throw '配置した Unison を認識できません。' }
[IO.File]::Delete("$($layout.tools)\Sync\unison\bin\libwinpthread-1.dll")
if (Test-NotesToolInstalled $unison) { throw '必要な DLL がない Unison を使えると判定しました。' }
# タスクと同じランチャーが、空白・日本語のあるパスで子の終了状態を返すこと。
Set-Content -LiteralPath "$Root\終了 結果.cmd" -Encoding ascii -Value '@exit /b 19'
$run = Start-Process "$tools\ScriptTask.exe" -ArgumentList "`"$Root\終了 結果.cmd`"" -PassThru -Wait
if ($run.ExitCode -ne 19 -or (Get-Content -Raw "$tools\task-errors.log") -notmatch 'exit=19') { throw 'タスクの失敗が伝わりません。' }
