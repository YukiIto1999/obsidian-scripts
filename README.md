# obsidian-scripts

自分の Windows PC で Obsidian の環境を組み直すための設定とスクリプトです。ノート本体、復習履歴、パスワードは入っていません。新しい PC では、**先にノートを復元し、中身を確かめてから自動同期を始めます。**

| 場所 | 役割 |
|---|---|
| `D:\Notes` | Obsidian で開く 5 つの Vault（保管・記事・言葉・学習・書庫） |
| `G:\マイドライブ\Vault` | [Unison とスマホの FolderSync](sync/README.md) が双方向に同期する中継先。削除も伝わる |
| `E:\NotesBackups\restic-notes` | [restic の暗号化バックアップ](backup/README.md)。毎晩 21 時に保存 |
| `D:\NotesTools` | 同期とバックアップの道具、暗号化した鍵、ログ、ブラウザー拡張 |

## 新しい PC に戻す

### 1. Windows と WSL を準備する

[dotfiles-wsl の Windows の準備](https://github.com/YukiIto1999/dotfiles-wsl/blob/main/docs/windows.md)に従って、PowerShell 7、Obsidian、Google Drive for desktop、Vivaldi を入れます。Google ドライブにログインし、上の表のドライブ文字でディスクを接続します。スマホの同期は一時停止し、PC の Obsidian は閉じてください。

本人用の `dotfiles-bootstrap <機体名> --finish` でこのリポジトリを取得します。WSL の `/run/secrets/notes/restic_password` には SOPS から元のパスワードを配備します。`dotfiles-doctor` が点検するのは PC の前提と配置です。ノートの復元やタスクの登録は行いません。

### 2. 復元元を一つ選ぶ

WSL で次を実行します。例は外付けディスクの最新の `notes` から戻す場合です。Google ドライブの方が新しく、すべてのファイルを読めるなら、両方の `restic` を `drive` に替えます。

```bash
cd ~/environment/obsidian-scripts
bash notes prepare restic --what-if
bash notes prepare restic
```

`prepare` は Notes Clipper をビルドし、Unison と restic を検証して配置します。Windows の鍵がなければ標準入力からパスワードを受け取り、現在のユーザーの DPAPI で暗号化します。プレビューではビルド、ダウンロード、鍵の作成を行いません。未配置の道具や鍵が必要な検査は実行時に行います。

復元先に `D:\Notes` があれば止まります。中身は消さないでください。復元先がなければ一時フォルダーに取り出し、5 つの Vault にノートと `.obsidian` があることを確認してから移します。プラグイン本体は Vault から戻し、[公開用の設定](vaults/README.md)は足りないファイルだけを補います。書庫の Book Props と同じ版の拡張も取得します。

**途中で止まったら**、エラーの原因を直し、`D:\Notes` がまだなければ同じコマンドを、復元済みなら `bash notes prepare existing` を実行します。既存の同期タスクは準備中も停止しません。再構築のときは事前にタスク スケジューラで「Notes Vault 同期」「Notes restic バックアップ」を無効にしてください。

### 3. 復元した内容を確認する

1. Obsidian で各フォルダーを Vault として開き、最近編集したノートと学習の復習履歴を確認します。学習の True Recall と書庫の Book Props が有効か確認します。
2. `vivaldi://extensions` でデベロッパーモードを有効にし、「パッケージ化されていない拡張機能を読み込む」で `D:\NotesTools\Clipper\dist` と `D:\NotesTools\BookProps\chrome` を選びます。更新時は同じ場所で再読み込みします。
3. [Notes Clipper](clipper/NOTES_CLIPPER.md) で文字を選ばずに記事を、選んで言葉を保存し、それぞれ `記事/保存`、`言葉/収集` にノートができることを確認します。[Book Props の接続手順](https://github.com/YukiIto1999/book-props/blob/main/docs/installation.md)に従って接続用フォルダーを選び、所持している本の表示を確認します。Vault 自体を接続用フォルダーに指定しないでください。

### 4. 自動実行を有効にする

`G:` にも 5 つの Vault があり、`E:` のバックアップを読める状態にします。復元した世代より新しいノートが他の端末にある場合は、先に差分を確認してください。

```bash
bash notes activate --what-if
bash notes activate
bash notes doctor --check-backup
```

`activate` は [`install.ps1`](install.ps1) を実行し、配置を更新してから、ログオン時と 15 分ごとの双方向同期、毎日 21 時のバックアップと古い世代の整理、デスクトップの「ノートを同期」を登録します。手動同期の結果が `Sync result: 0` で、Google ドライブへの転送が終わったら、[スマホの同期](sync/README.md#スマホ側android)を再開します。

## 更新と診断

- コードを更新したら Obsidian を閉じ、`bash notes prepare existing --what-if` で対象を確認し、`bash notes prepare existing` で再配置します。タスクやショートカットも変更した場合だけ `activate` をやり直します。ノート、既存の設定、Unison の同期履歴、登録済みの鍵は置き換えません。
- `bash notes doctor` は鍵を開かずに、Vault、プラグイン、道具、拡張、タスク、前回の実行結果を調べます。`--check-backup` を付けると、実際に保存先から最新の世代を読みます。ブラウザー内の許可とペアリング、ノートの内容は判定できません。
- 自動実行の失敗は `D:\NotesTools\task-errors.log` の日時と終了コードを `Sync\state\notes.log`、`restic\last-run.log` と照合します。[同期の競合](sync/README.md)や[個別のノートの復元](backup/README.md)はそれぞれの手順で扱います。
- 終了コードは成功が 0、実行失敗が 1、引数の誤りと診断の中断が 2 です。診断の警告だけなら 0 です。ビルドや外部コマンドの失敗時はその終了コードが返ることもあります。

## 変更と公開前の確認

設計の理由は [設計の判断](docs/decisions.md) にあります。Vault の設定は [取り込み手順](vaults/README.md)に従い、差分を確認します。接続情報、API キー、個人のプロンプト、ブックマーク、プラグインの `data.json` をコミットしません。公開するのは Vault 名、ドライブ構成、スケジュール、選んだ設定と道具です。

```bash
bash notes check
bash tests/history
betterleaks git --log-opts=HEAD --validation=false --redact .
```

`check` と [Windows の CI](.github/workflows/check.yml) は、設定の検査、Clipper のビルド、一時フォルダーでの導入・再実行・同期・バックアップ復元を行います。配布元への接続が必要です。実際の Vault、鍵、タスクは使いません。

`tests/history` は公開する履歴のメールアドレスとファイル名、betterleaks は秘密情報を調べます。[除外するのは旧版の DPAPI の変換式 1 行だけ](.betterleaksignore)です。ほかのブランチやタグを一緒に公開する場合は、そちらの履歴も確認してください。非公開リポジトリの古いコミットは履歴の書き換え後も参照できる場合があります。公開する場合は、検査済みの履歴だけを新しいリポジトリに送るのが安全です。

## ライセンス

自作部分は [MIT](LICENSE) です。Notes Clipper は公式 Obsidian Web Clipper 1.7.1 の改変版で、[元の著作権表示と MIT ライセンス](clipper/LICENSE)を保持しています。外部から取得する道具とプラグインには、それぞれの配布元のライセンスが適用されます。
