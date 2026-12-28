#Requires -Version 7
[CmdletBinding(SupportsShouldProcess)]
param([Parameter(Mandatory)][string]$Notes, [Parameter(Mandatory)][string]$Tools)
$ErrorActionPreference = 'Stop'
$plugin = "$Notes\書庫\.obsidian\plugins\book-props"
$manifest = Get-Content -LiteralPath "$plugin\manifest.json" -Raw | ConvertFrom-Json
$version = $manifest.version
if ($manifest.id -ne 'book-props' -or $version -notmatch '^\d+\.\d+\.\d+$' -or -not (Test-Path -LiteralPath "$plugin\main.js" -PathType Leaf)) {
  throw '書庫に Book Props プラグインを復元してからやり直してください。'
}
$dest = "$Tools\BookProps\chrome"
if ((Test-Path -LiteralPath "$dest\manifest.json") -and (Test-Path -LiteralPath "$dest\worker.js") -and
    (Get-Content -LiteralPath "$dest\manifest.json" -Raw | ConvertFrom-Json).version -eq $version) {
  Write-Host "変更なし: Book Props $version"
  return
}
if (-not $PSCmdlet.ShouldProcess($dest, "Book Props $version の拡張を配置")) { return }
$release = Invoke-RestMethod "https://api.github.com/repos/YukiIto1999/book-props/releases/tags/$version"
$asset = $release.assets | Where-Object name -eq "book-props-chrome-$version.zip"
if ($asset.digest -notmatch '^sha256:[0-9a-f]{64}$') { throw "Book Props $version の配布物を検証できません。" }
$temp = [IO.Directory]::CreateTempSubdirectory().FullName
try {
  $zip = "$temp\chrome.zip"
  Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip
  if ("sha256:$((Get-FileHash -LiteralPath $zip).Hash)" -ne $asset.digest) { throw 'Book Props の SHA-256 が一致しません。' }
  [IO.Compression.ZipFile]::ExtractToDirectory($zip, "$temp\chrome")
  if ((Get-Content -LiteralPath "$temp\chrome\manifest.json" -Raw | ConvertFrom-Json).version -ne $version -or
      -not [IO.File]::Exists("$temp\chrome\worker.js")) {
    throw 'Book Props の版か拡張機能のファイルを確認してください。'
  }
  # 同じ場所に展開し直し、ブラウザー側の拡張 ID と保留中の記録を引き継ぐ。
  $null = robocopy "$temp\chrome" $dest /MIR /XJ /R:2 /W:1 /NJH /NJS /NFL /NDL /NP
  if ($LASTEXITCODE -ge 8) { throw "Book Props の配置に失敗しました（robocopy $LASTEXITCODE）。" }
  Write-Host "配置しました: Book Props $version（$dest）"
} finally {
  Remove-Item -LiteralPath $temp -Recurse -Force
}
