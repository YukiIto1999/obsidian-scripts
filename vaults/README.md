# Vault の設定

ここには公開できる設定だけを置きます。ブックマーク、独自のプロンプト、API キー、Book Props とブラウザー拡張の接続情報は含みません。新しい PC では、まず Google ドライブか [restic のバックアップ](../backup/README.md) から `.obsidian` を含む Vault 全体を戻してください。

## 足りない設定を戻す

Obsidian を閉じ、Windows の PowerShell 7 でリポジトリのルートから実行します。`-Notes` は必須です。以下の `D:\Notes` は、[PC の設定](../README.md#pc-ごとに配置と役割を決める)の `notes`（各 Vault が並ぶ親フォルダー）に読み替えます。

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\vaults\restore.ps1 -Notes D:\Notes -WhatIf
pwsh -NoProfile -ExecutionPolicy Bypass -File .\vaults\restore.ps1 -Notes D:\Notes
```

`-WhatIf` で作成先を確かめてから、同じコマンドを `-WhatIf` なしで実行します。[同期する Vault](../sync/notes.prf) が一つでも欠けていれば、書き込む前に止まります。先に不足分を戻してから再実行してください。

`restore.ps1` は、各 Vault の `.obsidian` にないファイルだけを作ります。プラグインの `portable.json` は `plugins/<id>/data.json` として戻します。既にファイルがあれば、不足している項目があっても追記や上書きはしません。もう一度実行しても作成先が表示されなければ、設定ファイルは揃っています。

`plugins/<id>/manifest.json` は版の記録です。プラグイン本体と一緒に Vault から戻すため、このスクリプトでは写しません。本体がなければ、記録した版を確認して Obsidian のコミュニティプラグインから入れ直します。Book Props の接続が使えなければ、プラグインの設定でブラウザー拡張と接続し直してください。

## 設定の変更を記録する

Obsidian で設定を変えたらアプリを閉じ、次の順に実行します。

```powershell
pwsh -NoProfile -ExecutionPolicy Bypass -File .\vaults\capture.ps1 -Notes D:\Notes -WhatIf
pwsh -NoProfile -ExecutionPolicy Bypass -File .\vaults\capture.ps1 -Notes D:\Notes
pwsh -NoProfile -ExecutionPolicy Bypass -File .\vaults\check.ps1
```

`capture.ps1` は [公開する項目と値の一覧](portable.ps1) に従って、保存先、外観、プラグインの有効・無効、テンプレート、プロパティの型、プラグインの版と設定を記録します。Book Props は本の保存先だけ、True Recall は復習の間隔や表示、バックアップなどの設定が対象です。Vault 側にないファイルは記録を残し、未登録のファイルや項目は取り込みません。Vault には書き込みません。

`check.ps1` は実際の Vault を開かず、リポジトリにあるファイルと設定を検査します。登録済みの項目に許可していない値が入っているときは、値を表示せずに止まります。新しい設定を記録するときは、公開できる項目と値だけを一覧に加えてください。検査が通ったら、コミットの前に差分を確認します。
