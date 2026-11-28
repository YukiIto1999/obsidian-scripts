# バックアップ

`D:\Notes` を restic 0.19.1 で `E:\NotesBackups\restic-notes` へ暗号化して保存します。同期は削除も相手へ伝えるので、バックアップの代わりにはなりません。消したノートや壊れたノートは、ここから戻します。

## file と設定

| 項目 | 値 |
|---|---|
| 実行 | タスク「Notes restic バックアップ」が毎日 21 時に `backup.ps1` を Windows PowerShell 5.1 で実行する。21 時に PC が止まっていれば、次に起動したときに実行する |
| 対象 | `D:\Notes`（`.trash` を除く）、タグ `notes` |
| 保存先 | `E:\NotesBackups\restic-notes` |
| 残す世代 | 日ごと 7、週ごと 4、月ごと 6。保存のたびに `forget --prune` で整理する |
| ログ | `D:\NotesTools\restic\last-run.log`（毎回上書き） |

## パスワード

restic のパスワードは 2 か所にあります。

- `D:\NotesTools\restic\password.dpapi`：`backup.ps1` が読む file です。この Windows ユーザーの DPAPI で暗号化してあり、Windows を入れ直すと復号できなくなります。
- dotfiles-wsl の sops の `notes/restic_password`：値の正本です。WSL では `/run/secrets/notes/restic_password` に配備されます。

新しい PC や Windows を入れ直した後は、WSL から値を標準入力で渡して `password.dpapi` を作り直します。値は画面とコマンド引数に出しません。

```bash
cat /run/secrets/notes/restic_password | \
  pwsh.exe -NoProfile -ExecutionPolicy Bypass -File backup/set-password.ps1
```

パスワードを変えるときは、restic の鍵を変えた後に、sops の値と `password.dpapi` の両方を新しい値にします。

## 確かめ方

WSL から、リポジトリに書き込まずに世代の一覧を見られます。

```bash
nix shell nixpkgs#restic -c restic -r /mnt/e/NotesBackups/restic-notes \
  --password-file /run/secrets/notes/restic_password --no-lock snapshots
```

## 復元

戻すときは、いったん別のフォルダへ取り出してから必要なノートを写します。`D:\Notes` へ直接戻すと、戻した内容がそのまま同期でスマホへも伝わるためです。

```bash
nix shell nixpkgs#restic -c restic -r /mnt/e/NotesBackups/restic-notes \
  --password-file /run/secrets/notes/restic_password \
  restore latest --target /tmp/notes-restore
```

Windows で保存したので、取り出したファイルは `/tmp/notes-restore/D/Notes/...` に並びます。特定の世代から戻すときは、`latest` の代わりに `snapshots` で見た ID を指定します。取り出したフォルダは書き込みできない権限で戻ることがあるので、片付けるときは `chmod -R u+w /tmp/notes-restore` の後に消します。
