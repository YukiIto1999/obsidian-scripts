# 同期

[PC の設定](../README.md#pc-ごとに配置と役割を決める)の `notes` と `drive` を Unison 2.54.0 で双方向に同期します。`drive` が `null` ならこの PC からは同期しません。クラウドへの転送は Google Drive for desktop が、クラウドとスマホの間はスマホの FolderSync が受け持ちます。以下は `notes` が `D:\Notes`、`drive` が `G:\マイドライブ\Vault`、`tools` が `D:\NotesTools` の場合の例です。

## file

| file | 配置先 | 役目 |
|---|---|---|
| `notes.prf` | `D:\NotesTools\Sync\state\notes.prf` | 除外と安全確認の規則。配置時にその PC の同期先とログの場所を加える |
| `sync.cmd` | `D:\NotesTools\Sync\sync.cmd` | Unison を文字の UI で、問い合わせずに 1 回実行する。タスクがこれを呼ぶ |
| `SyncNotes.cmd` | `D:\NotesTools\Sync\SyncNotes.cmd` | `sync.cmd` を実行して結果を表示し、キーを待つ。デスクトップの「ノートを同期」の実体 |

Unison は環境変数 `UNISON` が指す `D:\NotesTools\Sync\state` を作業場所にします。そこには profile のほかに、前回の同期状態（`ar*`、`fp*` の archive）とログ `notes.log` があります。archive を消すと、次の同期が両側のファイルを「どちらでも変わったもの」として扱うので、初期化のつもりで消さないでください。`install.ps1` が書き換えるのは profile だけです。

## profile の決まりごと

- `mountpoint` には 5 つの Vault を並べています。どれかが片側で見つからないとき（`G:` がまだ見えていないときなど）、Unison は同期を止めます。空の `G:` と比べて、`D:` のノートを消す変更を伝えないための安全確認です。Vault を増やしたら、ここにも足します。
- `confirmbigdel` は、同期する場所の片側の中身が丸ごと消えたように見えるときに同期を止めます。
- 転送中に元のノートが更新されるなどして転送に失敗すると、Unison は失敗したファイルだけを両側で調べ直し、最大 2 回再試行します。転送できないままなら終了コードは `2` です。
- 次のファイルは端末ごとに違うので、同期しません。
  - `workspace.json`、`workspace-mobile.json`（Obsidian の画面の状態）
  - `書庫/.obsidian/plugins/book-props/data.json`（その PC の接続設定）。既にドライブにある古い写しは削除しません。スマホの FolderSync でも同じファイルを除外します。
  - 名前に `.nosync` を含むもの
  - `device-lock-*`（True Recall の端末ロック）、`*.tacitpart`
- 競合は自動で上書きせず、Unison はそのファイルを飛ばして残します。ログに `skipped` が出たら、両方の内容を見て片方を直してから同期し直します。

## 動かし方と確かめ方

- 自動：タスク「Notes Vault 同期」が 15 分ごととログオン時に動きます。
- 手動：デスクトップの「ノートを同期」を開くと、結果（`Sync result: 0` が成功）とログの場所が出ます。
- ログ：`D:\NotesTools\Sync\state\notes.log` に転送・スキップ・失敗の件数が出ます。`Synchronization incomplete` の後に再試行したときは、最後の結果は再試行した分だけです。同じ回に `skipped` があれば、再試行が成功しても競合は残ります。

Windows の同期が終わっても、Google ドライブがクラウドへ送り終えるまでは他の端末に届きません。

## スマホ側（Android）

スマホの設定はこのリポジトリでは管理できないので、ここに記録します。

| 項目 | 値 |
|---|---|
| アプリ | FolderSync Lite |
| ペア | 「Obsidian」。端末の `/storage/emulated/0/Vault` と Google ドライブの `/Vault` |
| 方式 | 双方向、削除も同期、競合は Skip、一時ファイル方式を使う、Instant Sync は無効 |
| スケジュール | `ObsidianSyncSchedule`、15 分ごと、Wi-Fi 接続時のみ |
| 前提 | FolderSync をバッテリー最適化から除外する（[公式の前提条件](https://foldersync.io/docs/help/permissions/)） |

FolderSync の履歴に「同期を開始しない - 接続タイプが許可されていません」と出た回は、ファイルを転送していません。スマホの Obsidian では、Vault のフォルダを一度ずつ Vault として開いておきます。
