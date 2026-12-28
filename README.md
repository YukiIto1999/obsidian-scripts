# obsidian-scripts

自分の Windows PC で Obsidian の環境を組み直すための設定とスクリプトです。ノート本体、復習履歴、パスワードは入っていません。新しい PC では、**先にノートを復元し、中身を確かめてから自動同期を始めます。**

## PC ごとに配置と役割を決める

WSL の `bash notes` は、dotfiles-wsl が機体ごとに用意する `/etc/dotfiles/notes.json` を読みます。以下はデスクトップの例です。ノート PC にも同じドライブを用意する必要はありません。

```json
{
  "notes": "D:\\Notes",
  "tools": "D:\\NotesTools",
  "drive": "G:\\マイドライブ\\Vault",
  "repository": "E:\\NotesBackups\\restic-notes"
}
```

| キー | 役割 |
|---|---|
| `notes` | Obsidian で開く 5 つの Vault（保管・記事・言葉・学習・書庫）の親フォルダー |
| `tools` | 道具、暗号化した鍵、ログ、ブラウザー拡張の配置先 |
| `drive` | [Unison とスマホの FolderSync](sync/README.md) が双方向に同期する中継先。削除も伝わる。`null` なら同期なし |
| `repository` | [restic の暗号化バックアップ](backup/README.md)の保存先。`null` ならバックアップなし。鍵も不要 |

たとえば同期だけを行う PC では `notes` と `tools` を `C:` 上の別々のフォルダーにし、`drive` にその PC から見える同期先を、`repository` に `null` を指定します。バックアップだけなら `drive` を `null` にします。両方 `null` なら手元の Vault と拡張だけを使います。この PC で編集した内容は他の端末にも世代バックアップにも届きません。

単独で使う場合は同じ形式の UTF-8 ファイルを作り、WSL で `export NOTES_CONFIG="$HOME/notes.json"` と指定します。Windows の PowerShell 7 で導入・復元・診断スクリプトを直接実行する場合は `-Config` でそのファイルの Windows パスを渡します。キーは上の 4 つだけで、どれも省略できません。パスはドライブ文字から始まる絶対パスにし、同じ場所や入れ子、ドライブ直下そのもの、`%`、`.` や `..` を使った相対指定は避けてください。パスワードは書きません。

## 新しい PC に戻す

### 1. Windows と WSL を準備する

[dotfiles-wsl の Windows の準備](https://github.com/YukiIto1999/dotfiles-wsl/blob/main/docs/windows.md)に従って、PowerShell 7、Obsidian、Vivaldi を入れます。同期する PC は Google Drive for desktop にログインし、バックアップを取る PC は保存先のディスクを接続します。スマホの同期は一時停止し、PC の Obsidian は閉じてください。以前のタスクがあれば、復元や配置変更の前にタスク スケジューラで「Notes Vault 同期」「Notes restic バックアップ」を無効にし、実行中の処理が終わるまで待ちます。

本人用の `dotfiles-bootstrap <機体名> --finish` でこのリポジトリを取得します。バックアップを使う場合だけ、WSL の `/run/secrets/notes/restic_password` に SOPS から元のパスワードを配備します。`dotfiles-doctor` が点検するのは PC の前提と配置です。ノートの復元やタスクの登録は行いません。

### 2. 復元元を一つ選ぶ

WSL で次を実行します。例は `repository` にある最新の `notes` から戻す場合です。Google ドライブから戻す場合は `drive` の設定と全ファイルが読めることを確認し、両方の `restic` を `drive` に替えます。すでに Vault を移した場合は `existing` を使います。両方 `null` の PC では、別途 `.obsidian` を含めて Vault をコピーしてから `existing` を使ってください。

```bash
cd ~/environment/obsidian-scripts
bash notes prepare restic --what-if
bash notes prepare restic
```

`prepare` は Notes Clipper をビルドし、同期する PC には Unison を、バックアップを取る PC には restic を検証して配置します。バックアップを使い、Windows に鍵がないときだけ標準入力からパスワードを受け取り、現在のユーザーの DPAPI で暗号化します。プレビューではビルド、ダウンロード、鍵の作成を行いません。未配置の道具や鍵が必要な検査は実行時に行います。

`drive` と `restic` では復元先の `notes` があれば止まります。中身は消さないでください。復元先がなければ一時フォルダーに取り出し、5 つの Vault にノートと `.obsidian` があることを確認してから移します。プラグイン本体は Vault から戻し、[公開用の設定](vaults/README.md)は足りないファイルだけを補います。

**途中で止まったら**、エラーの原因を直し、`notes` がまだなければ同じコマンドを、復元済みなら `bash notes prepare existing` を実行します。`prepare` は以前のタスクを止めません。

### 3. 復元した内容を確認する

1. Obsidian で各フォルダーを Vault として開き、最近編集したノートと学習の復習履歴を確認します。学習の True Recall と書庫の Book Props が有効か確認します。
2. `vivaldi://extensions` でデベロッパーモードを有効にし、「パッケージ化されていない拡張機能を読み込む」で `tools` の中の `Clipper\dist` を選びます。Book Props は [Chrome ウェブストア](https://chromewebstore.google.com/detail/book-props/nicjffaofhbhahkdmknplongeakgmffp)から入れます。すでに使っている場合は二重に入れないでください。
3. [Notes Clipper](clipper/NOTES_CLIPPER.md) で文字を選ばずに記事を、選んで言葉を保存し、それぞれ `記事/保存`、`言葉/収集` にノートができることを確認します。[Book Props の接続手順](https://github.com/YukiIto1999/book-props/blob/main/docs/installation.md)に従って接続用フォルダーを選び、所持している本の表示を確認します。Vault 自体を接続用フォルダーに指定しないでください。

**Book Props を手動で使う場合だけ**、このリポジトリのルートで Windows の PowerShell 7 から次を実行します。例のパスはこの PC の `notes` と `tools` に替えます。配置先を確認して `-WhatIf` を外すと、書庫のプラグインと同じ版で `BookProps\chrome` の中身を置き換えます。初回はそのフォルダーを Vivaldi に読み込み、更新後は同じ場所で再読み込みします。`prepare` は手動版の取得も更新もしません。

```powershell
.\book-props.ps1 -Notes 'D:\Notes' -Tools 'D:\NotesTools' -WhatIf
```

### 4. 自動実行を有効にする

同期する場合は `drive` にも 5 つの Vault があり、バックアップを取る場合は `repository` を読める状態にします。復元した世代より新しいノートが他の端末にある場合は、先に差分を確認してください。

```bash
bash notes activate --what-if
bash notes activate
bash notes doctor --check-backup
```

`activate` は設定に応じて、ログオン時と 15 分ごとの双方向同期、毎日 21 時のバックアップと古い世代の整理を登録します。同期する場合はデスクトップの「ノートを同期」を開き、結果が `Sync result: 0` で、Google ドライブへの転送が終わったら、[スマホの同期](sync/README.md#スマホ側android)を再開します。

**配置や役割を変えたときも `activate` が必要です。** Windows のタスクは WSL の設定を直接読みません。`tools` に置く `notes.json` と同期プロファイルに変更を反映し、使わなくなった役割のタスクは削除せず無効にします。同期をやめた場合は同期用のショートカットも削除します。以前の道具や鍵、ノートは移動も削除もしません。

両方の役割を外すだけなら、`drive` と `repository` を `null` にして `activate --what-if`、`activate` の順に実行します。`prepare` は不要で、保管庫を取り外した後でも止められます。`activate` はブラウザー拡張を変更しません。

## 更新と診断

- PowerShell を直接起動するタスクが残っている場合は、下の[旧タスクからの移行](#旧タスクからの移行)に従ってください。
- 再配置するときは、Obsidian を閉じ、配置先を使うタスクをタスク スケジューラで無効にして実行終了を待ちます。`bash notes prepare existing --what-if` で対象を確認し、`bash notes prepare existing` で再配置します。ノートと設定を確認してから `bash notes activate` で登録し直します。
- 再配置ではノート、既存の Vault の設定、Unison の同期履歴、登録済みの鍵は置き換えません。`tools` には専用のフォルダーを使い、別の用途の `notes.json` や `config.ps1` を置かないでください。
- `bash notes doctor` は鍵を開かずに、Vault、プラグイン、道具、Notes Clipper の配置、タスク、前回の実行結果を調べます。`--check-backup` を付けると、実際に保存先から最新の世代を読みます。ブラウザーで使用中の拡張の版やペアリング、ノートの内容は判定できません。
- 自動実行の失敗は `tools` の中の `task-errors.log` の日時と終了コードを `Sync\state\notes.log`、`restic\last-run.log` と照合します。[同期の競合](sync/README.md)や[個別のノートの復元](backup/README.md)はそれぞれの手順で扱います。
- 終了コードは成功が 0、実行失敗が 1、引数の誤りと診断の中断が 2 です。診断の警告だけなら 0 です。ビルドや外部コマンドの失敗時はその終了コードが返ることもあります。

### 旧タスクからの移行

タスク スケジューラで「Notes Vault 同期」「Notes restic バックアップ」の「操作」を確認します。`ScriptTask.exe` を使っていれば移行は不要です。`powershell.exe` を直接起動する旧版は、無効にするだけでは同名のタスクを登録し直せません。

1. 対象のタスクを無効にし、実行中の処理が終わるまで待ちます。引数が以前の `tools` の `Sync\sync.cmd` または `restic\backup.ps1` を呼んでいることを確認します。別の処理なら削除せず、ここで止めます。
2. 確認した旧タスクを XML にエクスポートし、そのタスクだけを削除します。`tools` も移す場合は、デスクトップの「ノートを同期」が以前の `Sync\SyncNotes.cmd` を開くものなら、ショートカットを別の場所に退避します。
3. `bash notes prepare existing` で配置し、ノートと同期先を確認してから `bash notes activate --what-if`、`bash notes activate` の順に実行します。`bash notes doctor` で登録を確認します。

## 変更と公開前の確認

設計の理由は [設計の判断](docs/decisions.md) にあります。Vault の設定は [取り込み手順](vaults/README.md)に従い、差分を確認します。接続情報、API キー、個人のプロンプト、ブックマーク、プラグインの `data.json` をコミットしません。公開するのは Vault 名、ドライブ構成、スケジュール、選んだ設定と道具です。

```bash
bash notes check
bash tests/history
betterleaks git --log-opts=HEAD --validation=false --redact .
```

`check` と [Windows の CI](.github/workflows/check.yml) は、設定の検査、Clipper のビルド、一時フォルダーでの導入・再実行・同期・バックアップ復元を行います。配布元への接続は必要ですが、機体の設定ファイルは不要です。実際の Vault や鍵は使いません。復元先との衝突を調べるためタスクの登録状態を読みますが、登録・変更・実行はしません。

`tests/history` は公開する履歴のメールアドレスとファイル名、betterleaks は秘密情報を調べます。[除外するのは旧版の DPAPI の変換式 1 行だけ](.betterleaksignore)です。ほかのブランチやタグを一緒に公開する場合は、そちらの履歴も確認してください。非公開リポジトリの古いコミットは履歴の書き換え後も参照できる場合があります。公開する場合は、検査済みの履歴だけを新しいリポジトリに送るのが安全です。

## ライセンス

自作部分は [MIT](LICENSE) です。Notes Clipper は公式 Obsidian Web Clipper 1.7.1 の改変版で、[元の著作権表示と MIT ライセンス](clipper/LICENSE)を保持しています。外部から取得する道具とプラグインには、それぞれの配布元のライセンスが適用されます。
