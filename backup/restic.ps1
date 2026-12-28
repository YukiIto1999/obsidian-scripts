# タスクからも呼ぶので Windows PowerShell 5.1 で動くようにする。
function Get-LocalPath([string]$Path) {
  if ($Path -notmatch '^[A-Za-z]:[\\/]+[^\\/]' -or $Path.Substring(2) -match '[:*?"<>|]|[. ]([\\/]|$)') {
    throw 'ドライブ文字から始まるローカルの絶対パスを指定してください。'
  }
  [IO.Path]::GetFullPath($Path).TrimEnd('\')
}

function Assert-RecoveryTasksDisabled([string]$Notes) {
  if ($Notes -ne 'D:\Notes') { return }
  $active = Get-ScheduledTask -TaskPath '\' | Where-Object {
    $_.TaskName -in 'Notes Vault 同期', 'Notes restic バックアップ' -and $_.State -ne 'Disabled'
  }
  if ($active) { throw '復元前にタスク スケジューラでノートの同期とバックアップを無効にしてください。' }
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
    $result = $process.StandardOutput.ReadToEnd()
    $process.WaitForExit()
    if ($Log) { [IO.File]::AppendAllText($Log, $result + $errors.GetAwaiter().GetResult()) }
    if ($process.ExitCode -ne 0) { throw "restic $($Arguments[0]) が失敗しました (exit=$($process.ExitCode))。" }
    $result
  }
  finally { $process.Dispose(); $secure.Dispose() }
}

function Backup-Notes([string]$Tools, [string]$Repository, [string]$Notes) {
  $log = Join-Path $Tools 'restic\last-run.log'
  [IO.File]::WriteAllText($log, '')
  $stage = '保存先、鍵、同期対象の確認'
  try {
    $Notes = Get-LocalPath $Notes
    $vaults = (Get-NotesProfile "$Tools\Sync\state\notes.prf").Vaults
    # 終了コード 3 でも世代は作られる。成功し、対象がそろった世代だけを復元と整理の対象にする。
    $stage = 'バックアップ（外付けディスクと Windows の鍵を確認してください）'
    $summary = Invoke-NotesRestic $Tools $Repository @('backup', $Notes, '--tag', 'notes-pending', '--exclude', '.trash', '--json', '--quiet') $log |
      ConvertFrom-Json
    if ($summary.snapshot_id -notmatch '^[0-9a-f]{64}$') { throw '保存した世代の ID を取得できません。' }
    $stage = '保存した Vault の一覧の確認'
    $tree = '/' + $Notes.Replace(':', '').Replace('\', '/')
    $null = Get-NotesSnapshot $Tools $Repository $vaults $summary.snapshot_id $tree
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

function Assert-VaultSet([string[]]$Expected, [string[]]$Actual) {
  if (-not $Actual -or (Compare-Object $Expected $Actual)) { throw 'Vault の一覧が notes.prf の mountpoint と一致しません。' }
}

function Get-NotesSnapshot([string]$Tools, [string]$Repository, [string[]]$Vaults, [string]$Id = 'latest', [string]$Tree = '/D/Notes') {
  $options = @('ls', '--no-lock', '--no-cache', '--json')
  if ($Id -eq 'latest') { $options += @('--tag', 'notes') }
  $listing = Invoke-NotesRestic $Tools $Repository ($options + @("${Id}:$Tree", '/'))
  $snapshot, $nodes = $listing.Trim() -split '\r?\n' | ForEach-Object { ConvertFrom-Json -InputObject $_ }
  if ($snapshot.message_type -ne 'snapshot' -or $snapshot.id -notmatch '^[0-9a-f]{64}$' -or -not $nodes) {
    throw 'タグ notes の最新の世代で /D/Notes を確認できません。'
  }
  Assert-VaultSet $Vaults @($nodes | Where-Object type -eq 'dir' | ForEach-Object { $_.name })
  $snapshot.id
}
