#Requires -Version 7
<#
.SYNOPSIS
  D:\Notes の各 Vault の .obsidian から、自分で決めた設定だけを vaults/<Vault 名>/ へ写す。

.DESCRIPTION
  写すのは .obsidian 直下の JSON、各プラグインの manifest.json と data.json、snippets の CSS である。
  Obsidian が開くたびに書き換える workspace と、プラグイン本体（main.js、styles.css）は写さない。
  Vault 側で消えた設定は、こちらからも消す。
  プラグインの設定に API key などの値が入っていたら、写さずに止める。
#>
param(
  [string]$Notes = 'D:\Notes'
)
$ErrorActionPreference = 'Stop'

function Assert-NoSecret([string]$Path) {
  $found = [Collections.Generic.List[string]]::new()
  function Walk($Node, [string]$Prefix) {
    if ($Node -is [Collections.IDictionary]) {
      foreach ($key in $Node.Keys) {
        $value = $Node[$key]
        if ($key -match '(?i)api_?key|token|secret|password' -and $value -is [string] -and $value) { $found.Add("$Prefix.$key") }
        Walk $value "$Prefix.$key"
      }
    }
    elseif ($Node -is [Collections.IList]) { foreach ($item in $Node) { Walk $item $Prefix } }
  }
  Walk (Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json -AsHashtable) ''
  if ($found.Count) { throw "秘密の値を含むため写しません: $Path ($($found -join ', '))" }
}

foreach ($vault in Get-ChildItem -LiteralPath $Notes -Directory | Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName '.obsidian') }) {
  $source = Join-Path $vault.FullName '.obsidian'
  $target = Join-Path $PSScriptRoot $vault.Name

  $files = @(
    Get-ChildItem -LiteralPath $source -File -Filter '*.json' | Where-Object Name -notlike 'workspace*'
    Get-ChildItem -LiteralPath (Join-Path $source 'plugins') -Directory -ErrorAction SilentlyContinue |
      ForEach-Object { Get-ChildItem -LiteralPath $_.FullName -File | Where-Object Name -in 'manifest.json', 'data.json' }
    Get-ChildItem -LiteralPath (Join-Path $source 'snippets') -File -Filter '*.css' -ErrorAction SilentlyContinue
  )
  $wanted = @{}
  foreach ($file in $files) {
    if ($file.Name -eq 'data.json') { Assert-NoSecret $file.FullName }
    $wanted[$file.FullName.Substring($source.Length + 1)] = $file.FullName
  }

  if (Test-Path -LiteralPath $target) {
    foreach ($old in Get-ChildItem -LiteralPath $target -File -Recurse) {
      if (-not $wanted.ContainsKey($old.FullName.Substring($target.Length + 1))) { Remove-Item -LiteralPath $old.FullName }
    }
  }
  foreach ($relative in $wanted.Keys) {
    $to = Join-Path $target $relative
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
    Copy-Item -LiteralPath $wanted[$relative] -Destination $to -Force
  }
  "{0}: {1} 件" -f $vault.Name, $wanted.Count
}
