# obsidian-scripts

Windows の PC で使っている Obsidian のノートを、スマホと同期し、毎晩バックアップし、ブラウザーから保存するための仕組みです。その設定と道具をまとめています。自分の PC 専用で、公開して配るものではありません。

## 全体像

```
ブラウザー（Vivaldi）
  └─ Notes Clipper ──────────────▶ D:\Notes（Obsidian の Vault）
                                     │  ├─ Unison（15 分ごと）◀──▶ G:\マイドライブ\Vault ◀─ Google ドライブ ─▶ スマホ（FolderSync）
                                     │  └─ restic（毎晩 21 時）──▶ E:\NotesBackups\restic-notes
```

- ノートの本体は `D:\Notes` の Vault（保管・記事・言葉・学習・書庫）です。
- Google ドライブは保存場所ではなく、スマホとの中継に使っています。Vault を `G:` に直接置かない理由は [設計の判断](docs/decisions.md) にあります。
- 同期とバックアップの道具と script は `D:\NotesTools` に置き、Windows のタスク スケジューラから動かします。

## 構成

| 場所 | 中身 | 配置先 |
|---|---|---|
| [`sync/`](sync/README.md) | Unison の profile と実行 script | `D:\NotesTools\Sync` |
| [`backup/`](backup/README.md) | restic の実行 script とパスワードの登録 script | `D:\NotesTools\restic` |
| [`clipper/`](clipper/NOTES_CLIPPER.md) | 公式の Obsidian Web Clipper 1.7.1 を改造した Notes Clipper | `D:\NotesTools\Clipper\dist` |
| [`vaults/`](vaults/README.md) | 各 Vault の `.obsidian` のうち、自分で決めた設定の写し | 配置しない（記録用） |
| `ScriptTask.cs` | 同期とバックアップを画面に出さずに実行するプログラム | `D:\NotesTools\ScriptTask.exe` |
| `install.ps1` | 上の配置、道具の取得、タスクとショートカットの登録 | — |
| [`docs/decisions.md`](docs/decisions.md) | この仕組みを選んだ理由 | — |

書庫の Vault で使っている Obsidian プラグインの [book-props](https://github.com/YukiIto1999/book-props) は、公開して配る製品なので別のリポジトリで管理しています。この仕組みとの関係は [設計の判断](docs/decisions.md#book-props-は別のリポジトリにする) にあります。

## 配置と更新

設定や script を変えるときは、このリポジトリで編集してから `install.ps1` で配置し、動作を確かめて commit します。`D:\NotesTools` の中を直接書き換えると、次の配置で上書きされます。

`install.ps1` は PowerShell 7 で、Windows 側から実行します。WSL の checkout を開くと実行ポリシーで止められるので、`-ExecutionPolicy Bypass` を付けます。先に `-WhatIf` で変更する内容を確かめます。

```powershell
$repo = '\\wsl.localhost\NixOS\home\nixos\environment\obsidian-scripts'
pwsh -NoProfile -ExecutionPolicy Bypass -File "$repo\install.ps1" -WhatIf
pwsh -NoProfile -ExecutionPolicy Bypass -File "$repo\install.ps1"
```

`install.ps1` が行うことは次のとおりです。何度実行しても構いません。内容が同じ file は書き換えず、Unison の同期状態と restic のパスワード file には触れません。

1. Unison と restic を、版と SHA-256 を固定した公式の配布物から取得する（既に同じものがあれば何もしない）。
2. `sync/` と `backup/` の file を、Windows で動く改行と文字コードに直して `D:\NotesTools` へ書く。
3. Windows に付属する PowerShell 5.1 で `ScriptTask.exe` を作り、タスク「Notes Vault 同期」（15 分ごととログオン時）と「Notes restic バックアップ」（毎日 21 時）を登録する。
4. デスクトップに「ノートを同期」を作る。
5. `clipper/dist` がビルドしてあれば、`D:\NotesTools\Clipper\dist` へ写す。

## 自動実行の確認

自動実行中はターミナルが開きません。手動で結果を見たいときは、デスクトップの「ノートを同期」を開きます。

タスク スケジューラの「前回の実行結果」が `0x0` なら正常終了です。失敗したときは `D:\NotesTools\task-errors.log` の日時、スクリプト名、終了コードを、[同期のログ](sync/README.md#動かし方と確かめ方)か[バックアップのログ](backup/README.md#file-と設定)と照らし合わせます。

## 新しい PC で組み直すとき

1. Obsidian、Google Drive for desktop（`G:\マイドライブ` が見えること）、PowerShell 7 を入れ、ノートの外付けディスクを `E:` にする。
2. `D:\Notes` に Vault を戻す。Google ドライブの `Vault` から写すか、[バックアップ](backup/README.md#復元)から戻す。
3. `install.ps1` を実行する。
4. restic のパスワード file を作る（[手順](backup/README.md#パスワード)）。
5. Clipper をビルドして配置し、Vivaldi に読み込ませる（[手順](clipper/NOTES_CLIPPER.md#ビルドと読み込み)）。
6. Obsidian のプラグインを入れ、`vaults/` の設定を各 Vault の `.obsidian` へ戻す（[手順](vaults/README.md)）。
