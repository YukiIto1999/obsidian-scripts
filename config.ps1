# PC ごとの配置を表す設定ファイル（UTF-8 の JSON）を読む。
# 導入、診断、復元のほか、タスクのバックアップが Windows PowerShell 5.1 で読むので、5.1 で動くようにする。
#
#   {"notes":"D:\\Notes","tools":"D:\\NotesTools","drive":"G:\\マイドライブ\\Vault","repository":"E:\\NotesBackups\\restic-notes"}
#
# 4 つのキーはすべて必須。drive が null なら同期を、repository が null ならバックアップを、この PC では行わない。

function Get-LocalPath([string]$Path) {
  # 制御文字はプロファイルの行を、% はタスクと cmd の環境変数の展開を壊すので受け付けない。
  if ($Path -notmatch '^[A-Za-z]:[\\/]+[^\\/]' -or $Path.Substring(2) -match '[:*?"<>|%\x00-\x1f]|[. ]([\\/]|$)') {
    throw 'ドライブ文字から始まるローカルの絶対パスを指定してください。'
  }
  [IO.Path]::GetFullPath($Path).TrimEnd('\')
}

function Test-NotesPathWithin([string]$Path, [string]$Root) {
  $Path -eq $Root -or $Path.StartsWith("$Root\", [StringComparison]::OrdinalIgnoreCase)
}

function Read-NotesConfig([string]$Path) {
  if (-not $Path) { throw '設定ファイルを -Config で指定してください。' }
  try { $text = [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false, $true)) }
  catch [Text.DecoderFallbackException] { throw "設定ファイルを UTF-8 で保存してください: $Path" }
  catch { throw "設定ファイルを読めません: $Path" }
  if ($text -notmatch '^\s*\{') { throw "設定ファイルには JSON オブジェクトを指定してください: $Path" }
  try { $data = ConvertFrom-Json -InputObject $text -ErrorAction Stop }
  catch { throw "設定ファイルが JSON ではありません: $Path" }
  $keys = 'notes', 'tools', 'drive', 'repository'
  $names = @(if ($data -is [Management.Automation.PSCustomObject]) { $data.PSObject.Properties | ForEach-Object { $_.Name } })
  if ($names.Count -ne $keys.Count -or @($keys | Where-Object { $names -cnotcontains $_ }).Count) {
    throw "設定ファイルには notes、tools、drive、repository の 4 つのキーだけを書いてください: $Path"
  }
  $config = [ordered]@{}
  foreach ($key in $keys) {
    $value = $data.$key
    if ($null -eq $value -and $key -in 'drive', 'repository') { $config[$key] = $null; continue }
    if ($value -isnot [string]) { throw "設定の $key には Windows の絶対パスを書いてください$(if ($key -in 'drive', 'repository') { '（使わないときは null）' })。" }
    try { $config[$key] = Get-LocalPath $value }
    catch { throw "設定の $key には、ドライブ文字から始まるローカルの絶対パスを書いてください。" }
  }
  # 同期とバックアップの対象、道具、保存先が入れ子になると、互いの中身を同期や保存に巻き込む。
  for ($i = 0; $i -lt $keys.Count; $i++) {
    for ($j = $i + 1; $j -lt $keys.Count; $j++) {
      $a = $config[$keys[$i]]
      $b = $config[$keys[$j]]
      if ($a -and $b -and ((Test-NotesPathWithin $a $b) -or (Test-NotesPathWithin $b $a))) {
        throw "設定の $($keys[$i]) と $($keys[$j]) が同じ場所か入れ子です: $a、$b"
      }
    }
  }
  [pscustomobject]@{
    Notes = $config.notes; Tools = $config.tools; Drive = $config.drive; Repository = $config.repository
  }
}

# 導入先に置く写し。値は Read-NotesConfig で正規化したもの。
function ConvertTo-NotesConfigJson($Config) {
  ConvertTo-Json -InputObject ([ordered]@{
    notes = $Config.Notes; tools = $Config.Tools; drive = $Config.Drive; repository = $Config.Repository
  })
}

function Test-NotesConfigEqual($A, $B) {
  $A.Notes -ceq $B.Notes -and $A.Tools -ceq $B.Tools -and $A.Drive -ceq $B.Drive -and $A.Repository -ceq $B.Repository
}
