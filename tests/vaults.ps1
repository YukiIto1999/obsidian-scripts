#Requires -Version 7
$ErrorActionPreference = 'Stop'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid())
$vaults = Join-Path $tmp 'vaults'
$notes = Join-Path $tmp 'Notes'

function Put([string]$Path, [string]$Content) {
  [void][IO.Directory]::CreateDirectory((Split-Path $Path -Parent))
  [IO.File]::WriteAllText($Path, $Content)
}

function Expect-Rejection([scriptblock]$Action) {
  try { & $Action }
  catch {
    if ($_ | Out-String | Select-String 'PRIVATE') { throw 'エラーに設定の内容が含まれています。' }
    return
  }
  throw '拒否するはずの操作が成功しました。'
}

try {
  [void][IO.Directory]::CreateDirectory("$tmp/sync")
  Copy-Item -LiteralPath "$PSScriptRoot/../sync/notes.prf" -Destination "$tmp/sync"
  Copy-Item -LiteralPath "$PSScriptRoot/../vaults" -Destination $vaults -Recurse -Force
  & "$vaults/check.ps1"
  $names = (Get-ChildItem -LiteralPath $vaults -Directory).Name
  foreach ($name in $names) {
    if ($name -ne '書庫') { [void][IO.Directory]::CreateDirectory("$notes/$name") }
  }
  Expect-Rejection { & "$vaults/restore.ps1" -Notes $notes }
  if (Get-ChildItem -LiteralPath $notes -Force -Recurse -Filter '.obsidian') { throw 'Vault 不足で部分的に復元しました。' }
  [void][IO.Directory]::CreateDirectory("$notes/書庫")
  & "$vaults/restore.ps1" -Notes $notes -WhatIf
  if (Get-ChildItem -LiteralPath $notes -Force -Recurse -Filter '.obsidian') { throw 'プレビューで書き込みました。' }

  $study = "$notes/学習/.obsidian"
  $recall = "$study/plugins/true-recall"
  $book = "$notes/書庫/.obsidian/plugins/book-props"
  $local = '{"openRouterApiKey":"PRIVATE","assistantInstructions":"PRIVATE"}'
  Put "$recall/data.json" $local
  Put "$recall/main.js" 'PRIVATE'
  Put "$study/app.json" '{"custom":"PRIVATE"}'
  & "$vaults/restore.ps1" -Notes $notes
  if ([IO.File]::ReadAllText("$recall/data.json") -cne $local -or
      [IO.File]::ReadAllText("$recall/main.js") -cne 'PRIVATE' -or
      [IO.File]::ReadAllText("$study/app.json") -cne '{"custom":"PRIVATE"}') { throw '手元の設定か本体が変わりました。' }
  $bookSettings = Get-Content -LiteralPath "$book/data.json" -Raw | ConvertFrom-Json
  if ($bookSettings.folder -cne '本' -or @($bookSettings.PSObject.Properties).Count -ne 1) { throw 'Book Props の保存先以外が復元されました。' }
  if ((Test-Path -LiteralPath "$book/manifest.json") -or (Test-Path -LiteralPath "$book/portable.json")) { throw 'プラグインの設定以外が復元されました。' }
  foreach ($name in $names) {
    if (-not (Test-Path -LiteralPath "$notes/$name/.obsidian/core-plugins.json" -PathType Leaf)) { throw 'コアプラグインの設定がありません。' }
  }
  $stamp = [datetime]'2000-01-01T00:00:00Z'
  [IO.File]::SetLastWriteTimeUtc("$book/data.json", $stamp)
  & "$vaults/restore.ps1" -Notes $notes
  if ([IO.File]::GetLastWriteTimeUtc("$book/data.json") -ne $stamp.ToUniversalTime()) { throw '再実行で設定が書き直されました。' }

  Put "$notes/未登録/.obsidian/app.json" '{"custom":"PRIVATE"}'
  Put "$study/bookmarks.json" '{"items":["PRIVATE"]}'
  Put "$study/other.json" '{"content":"PRIVATE"}'
  Put "$study/plugins/unknown/data.json" '{"custom":"PRIVATE"}'
  Put "$study/app.json" '{"promptDelete":false,"custom":"PRIVATE"}'
  Put "$book/data.json" '{"folder":"本","host":"PRIVATE","port":1234,"extensionId":"PRIVATE","grant":{"id":"PRIVATE"}}'
  Put "$recall/data.json" '{"newCardsPerDay":31,"rMode":{"enabled":true,"custom":"PRIVATE"},"assistantInstructions":"PRIVATE","generationPresets":[{"prompt":"PRIVATE"}],"openRouterApiKey":"PRIVATE"}'
  $output = & "$vaults/capture.ps1" -Notes $notes *>&1
  if (($output | Out-String) -match 'PRIVATE' -or (Get-ChildItem -LiteralPath $vaults -Recurse -File | Select-String 'PRIVATE')) { throw '非公開の内容が写りました。' }
  if ((Test-Path -LiteralPath "$vaults/未登録") -or (Test-Path -LiteralPath "$vaults/学習/plugins/unknown")) { throw '未登録の設定が写りました。' }
  & "$vaults/check.ps1"
  $portable = "$vaults/学習/plugins/true-recall/portable.json"
  $fresh = Join-Path $tmp 'fresh'
  foreach ($name in $names) { [void][IO.Directory]::CreateDirectory("$fresh/$name") }
  & "$vaults/restore.ps1" -Notes $fresh
  $settings = Get-Content -LiteralPath "$fresh/学習/.obsidian/plugins/true-recall/data.json" -Raw | ConvertFrom-Json
  $app = Get-Content -LiteralPath "$fresh/学習/.obsidian/app.json" -Raw | ConvertFrom-Json
  if ($settings.newCardsPerDay -ne 31 -or $settings.rMode.enabled -ne $true -or $app.promptDelete -ne $false) { throw '変更した設定を別の PC に復元できません。' }

  Put "$recall/data.json" '{"newCardsPerDay":"PRIVATE"}'
  Expect-Rejection { & "$vaults/capture.ps1" -Notes $notes }
  Put "$recall/data.json" '{PRIVATE}'
  Expect-Rejection { & "$vaults/capture.ps1" -Notes $notes }
  Put "$vaults/学習/bookmarks.json" '{}'
  Expect-Rejection { & "$vaults/check.ps1" }
  Remove-Item -LiteralPath "$vaults/学習/bookmarks.json"
  Put $portable '{"rMode":{"enabled":true,"extra":"PRIVATE"}}'
  Expect-Rejection { & "$vaults/check.ps1" }
  Put $portable '{"reviewMode":"PRIVATE"}'
  Expect-Rejection { & "$vaults/check.ps1" }
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force }
