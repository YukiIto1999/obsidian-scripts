# タスクからも呼ぶので Windows PowerShell 5.1 で動くようにする。
# リポジトリでは backup\..\config.ps1、導入先では restic\..\config.ps1 を読む。
. "$PSScriptRoot\..\config.ps1"

function Assert-NotesSource($Config, [string]$Source) {
  if ($Source -eq 'Drive' -and -not $Config.Drive) { throw '設定の drive が null なので、Google ドライブからは復元できません。' }
  if ($Source -eq 'Restic' -and -not $Config.Repository) { throw '設定の repository が null なので、restic からは復元できません。' }
}

# restic は Windows の絶対パス D:\Notes をスナップショットの中で /D/Notes として保存する。
function Get-ResticTree([string]$Path) {
  '/' + (Get-LocalPath $Path).Replace(':', '').Replace('\', '/')
}

function Assert-NoLink([string]$Path) {
  for ($item = [IO.DirectoryInfo]::new($Path); $item; $item = $item.Parent) {
    if ([IO.File]::GetAttributes($item.FullName) -band [IO.FileAttributes]::ReparsePoint) {
      throw "リンクを含むパスは使えません: $Path"
    }
  }
}

function Invoke-NotesRestic([string]$Tools, [string]$Repository, [string[]]$Arguments, [string]$Log) {
  $bin = Join-Path (Get-LocalPath $Tools) 'restic'
  $repo = Get-LocalPath $Repository
  Assert-NoLink $repo
  Assert-NoLink "$bin\restic.exe"
  Assert-NoLink "$bin\password.dpapi"
  try { $secure = ConvertTo-SecureString -String ([IO.File]::ReadAllText("$bin\password.dpapi").Trim()) -ErrorAction Stop }
  catch { throw 'password.dpapi を復号できません。登録した Windows ユーザーを確認してください。' }

  # DPAPI の値を復号して restic の標準入力だけに渡す。親の環境変数は変えない。
  $start = [Diagnostics.ProcessStartInfo]::new("$bin\restic.exe")
  $start.UseShellExecute = $false
  $start.CreateNoWindow = $true
  $start.RedirectStandardInput = $start.RedirectStandardOutput = $start.RedirectStandardError = $true
  $start.StandardOutputEncoding = $start.StandardErrorEncoding = [Text.Encoding]::UTF8
  foreach ($key in @($start.EnvironmentVariables.Keys)) {
    if ($key -like 'RESTIC_*') { $start.EnvironmentVariables.Remove($key) }
  }
  $start.EnvironmentVariables['RESTIC_REPOSITORY'] = $repo
  # 引数は固定のオプション、ID、検査済みの絶対パスだけ。5.1 では ArgumentList が使えない。
  $start.Arguments = '"' + ($Arguments -join '" "') + '"'
  $process = [Diagnostics.Process]::Start($start)
  try {
    $errors = $process.StandardError.ReadToEndAsync()
    $bytes = [Text.Encoding]::UTF8.GetBytes([Net.NetworkCredential]::new('', $secure).Password + "`n")
    try { $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length) }
    finally {
      [Array]::Clear($bytes, 0, $bytes.Length)
      $process.StandardInput.BaseStream.Close()
    }
    # ls は全ファイルの一覧になる。メモリやログにためず、1 件ずつ検査に渡す。
    $result = $null
    if ($Arguments[0] -eq 'ls') {
      while ($null -ne ($line = $process.StandardOutput.ReadLine())) { $line }
    }
    else { $result = $process.StandardOutput.ReadToEnd() }
    $process.WaitForExit()
    if ($Log) { [IO.File]::AppendAllText($Log, $result + $errors.GetAwaiter().GetResult()) }
    if ($process.ExitCode -ne 0) { throw "restic $($Arguments[0]) が失敗しました (exit=$($process.ExitCode))。" }
    if ($null -ne $result) { $result }
  }
  finally { $process.Dispose(); $secure.Dispose() }
}

function Backup-Notes([string]$Tools, [string]$Repository, [string]$Notes) {
  $log = Join-Path $Tools 'restic\last-run.log'
  [IO.File]::WriteAllText($log, '')
  $stage = '保存先、鍵、同期対象の確認'
  try {
    $Notes = Get-LocalPath $Notes
    $vaults = (Get-NotesProfile "$Tools\restic\notes.prf").Vaults
    # 終了コード 3 でも世代は作られる。成功し、対象がそろった世代だけを復元と整理の対象にする。
    $stage = 'バックアップ（外付けディスクと Windows の鍵を確認してください）'
    $summary = Invoke-NotesRestic $Tools $Repository @('backup', $Notes, '--tag', 'notes-pending', '--exclude', '.trash', '--json', '--quiet') $log |
      ConvertFrom-Json
    if ($summary.snapshot_id -notmatch '^[0-9a-f]{64}$') { throw '保存した世代の ID を取得できません。' }
    $stage = '保存した Vault の設定とノートの確認'
    $null = Get-NotesSnapshot $Tools $Repository $vaults $summary.snapshot_id (Get-ResticTree $Notes)
    $stage = 'notes タグの設定'
    $tag = Invoke-NotesRestic $Tools $Repository @('tag', '--set', 'notes', '--json', $summary.snapshot_id) $log
    $changed = ($tag.Trim() -split '\r?\n')[-1] | ConvertFrom-Json
    if ($changed.changed_snapshots -ne 1) { throw '保存した世代に notes タグを付けられません。' }

    $stage = '古い世代の整理'
    $null = Invoke-NotesRestic $Tools $Repository @('forget', '--tag', 'notes', '--keep-daily', '7', '--keep-weekly', '4', '--keep-monthly', '6', '--prune') $log
  } catch {
    [IO.File]::AppendAllText($log, "失敗: $stage`r`n")
    throw
  }
}

function Get-NotesProfile([string]$Path = "$PSScriptRoot\..\sync\notes.prf") {
  $profile = @{ Vaults = @(); Name = @(); Path = @() }
  foreach ($line in Get-Content -LiteralPath $Path -Encoding UTF8) {
    if ($line -match '^\s*mountpoint\s*=\s*(.+?)\s*$') {
      $name = $Matches[1]
      if ($name -match '[\\/:*?"<>|]|[. ]$' -or $name -in $profile.Vaults) { throw 'notes.prf の mountpoint が不正です。' }
      $profile.Vaults += $name
    }
    elseif ($line -match '^\s*ignore\s*=\s*(Name|Path)\s+(.+?)\s*$') {
      $profile[$Matches[1]] += $Matches[2]
    }
    elseif ($line -match '^\s*(mountpoint|ignore)\b') { throw "notes.prf の指定を解釈できません: $line" }
  }
  if (-not $profile.Vaults.Count) { throw 'notes.prf に mountpoint がありません。' }
  $profile
}

# restic ls と復元時の走査から、種類と Vault の親を起点とするパスを受け取る。
function Assert-NotesTree([string[]]$Expected) {
  begin {
    $vaults = [Collections.Generic.List[string]]::new()
    $settings = @{}
    $content = @{}
  }
  process {
    $path = $_.path
    if ($_.type -eq 'dir') {
      if ($path -match '^/([^/]+)$') { $vaults.Add($Matches[1]) }
      elseif ($path -match '^/([^/]+)/\.obsidian$') { $settings[$Matches[1]] = $true }
    }
    elseif ($_.type -eq 'file') {
      if ($path -match '^/([^/]+)/(?!\.obsidian/|\.trash/).+\.md$') { $content[$Matches[1]] = $true }
    }
    else { throw "リンクなど復元できない項目があります: $path" }
  }
  end {
    if (-not $vaults.Count -or (Compare-Object $Expected $vaults)) { throw 'Vault の一覧が notes.prf の mountpoint と一致しません。' }
    foreach ($vault in $Expected) {
      if (-not $settings[$vault] -or -not $content[$vault]) { throw "Vault に .obsidian またはノートがありません: $vault" }
    }
  }
}

# 世代と、その中の Vault が並ぶ木を返す。最新の世代は、どの PC のどの場所から保存したものでもよい。
function Get-NotesSnapshot([string]$Tools, [string]$Repository, [string[]]$Vaults, [string]$Id = 'latest', [string]$Tree) {
  if ($Id -eq 'latest') {
    $latest = @(Invoke-NotesRestic $Tools $Repository @('snapshots', 'latest', '--tag', 'notes', '--no-lock', '--no-cache', '--json') |
      ConvertFrom-Json | ForEach-Object { $_ })
    if ($latest.Count -ne 1 -or $latest[0].id -notmatch '^[0-9a-f]{64}$' -or @($latest[0].paths).Count -ne 1) {
      throw 'タグ notes の最新の世代を確認できません。'
    }
    $Id = $latest[0].id
    $Tree = Get-ResticTree $latest[0].paths[0]
  }
  $snapshot = $null
  Invoke-NotesRestic $Tools $Repository @('ls', '--no-lock', '--no-cache', '--json', "${Id}:$Tree") |
    ForEach-Object {
      $entry = ConvertFrom-Json -InputObject $_
      if ($entry.message_type -eq 'snapshot') { $snapshot = $entry }
      else { $entry }
    } | Assert-NotesTree $Vaults
  if ($snapshot.id -ne $Id) { throw "世代 $($Id.Substring(0, 8)) の $Tree を確認できません。" }
  [pscustomobject]@{ Id = $Id; Tree = $Tree }
}
