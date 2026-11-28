# D:\Notes を restic で E:\NotesBackups\restic-notes へ保存し、古い世代を整理する。
# タスク「Notes restic バックアップ」が Windows PowerShell 5.1 で毎晩 21 時に実行する。
$ErrorActionPreference = 'Stop'

$tools = 'D:\NotesTools\restic'
$log = Join-Path $tools 'last-run.log'
$restic = Join-Path $tools 'restic.exe'

# パスワードは、この Windows ユーザーの DPAPI で暗号化した file から読む（作り方は backup/README.md）
$secure = Get-Content -LiteralPath (Join-Path $tools 'password.dpapi') | ConvertTo-SecureString
$env:RESTIC_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR([Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure))
$env:RESTIC_REPOSITORY = 'E:\NotesBackups\restic-notes'

& $restic backup 'D:\Notes' --tag notes --exclude '.trash' *> $log
# 終了コード 3 は一部のファイルを読めなかったことを示し、スナップショットは作られている
if ($LASTEXITCODE -gt 0 -and $LASTEXITCODE -ne 3) { exit $LASTEXITCODE }

& $restic forget --tag notes --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune *>> $log
exit $LASTEXITCODE
