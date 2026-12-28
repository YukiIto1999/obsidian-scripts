# 配布物と展開した実行ファイルを、導入時と診断時に同じ値で照合する。Role はその道具を使う役割。
function Get-NotesTools([string]$root) {
  @{
    Name      = 'Unison 2.54.0'
    Role      = 'Sync'
    Url       = 'https://github.com/bcpierce00/unison/releases/download/v2.54.0/unison-2.54.0-windows-x86_64.zip'
    ZipSha256 = '8E0C9070824DC7E3F207D54C8AFDEC1AF55AC26AF2740D0D5D7B6E00C44D5FAB'
    Exe       = "$root\Sync\unison\bin\unison.exe"
    ExeSha256 = '35C50719ABA21B57AB6A0110A4038C9D5C019EEA24D7F024AF59F1E4D6C1059D'
    # unison.exe は同じ bin の DLL を読むので bin を丸ごと置く。
    Dll       = "$root\Sync\unison\bin\libwinpthread-1.dll"
    Entry     = 'unison-2.54.0-windows-x86_64/bin/'
  }
  @{
    Name      = 'restic 0.19.1'
    Role      = 'Backup'
    Url       = 'https://github.com/restic/restic/releases/download/v0.19.1/restic_0.19.1_windows_amd64.zip'
    ZipSha256 = 'DA948AD707ED690426473AABA2046CD61F8F90F6F0E7DAB6BE0D5796531DE67D'
    Exe       = "$root\restic\restic.exe"
    ExeSha256 = 'B0DD1FD21EEA5D8FE1325F55F7118213C21F36DE8A261E04C0624A5AB9FD7830'
    Entry     = 'restic_0.19.1_windows_amd64.exe'
  }
}

function Test-NotesToolInstalled([hashtable]$Tool) {
  [IO.File]::Exists($Tool.Exe) -and (-not $Tool.Dll -or [IO.File]::Exists($Tool.Dll)) -and
    (Get-FileHash -LiteralPath $Tool.Exe).Hash -eq $Tool.ExeSha256
}
