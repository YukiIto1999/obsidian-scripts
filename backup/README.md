# バックアップ

[PC の設定](../README.md#pc-ごとに配置と役割を決める)の `notes` を毎晩 21 時に restic 0.19.1 で暗号化し、`repository` に保存します。`repository` が `null` の PC では、この手順も鍵も不要です。同期では削除も相手に伝わるので、消したノートを取り戻すにはバックアップを使います。以下のドライブ文字とパスはデスクトップの例です。

## パスワード

新しい PC には、外付けディスクの**既存のリポジトリ**と、そのパスワードが必要です。リポジトリを初期化し直さないでください。パスワードの正本は dotfiles-wsl の sops の `notes/restic_password` です。Windows 側では、登録したユーザーの DPAPI で暗号化した `D:\NotesTools\restic\password.dpapi` を使います。別の PC にこのファイルを移しても使えません。

登録するには、WSL でこのリポジトリのルートから次を実行します。値は画面に表示せず、標準入力で渡します。

```bash
'/mnt/c/Program Files/PowerShell/7/pwsh.exe' -NoProfile -NonInteractive -ExecutionPolicy Bypass \
  -File "$(wslpath -w "$PWD/backup/set-password.ps1")" \
  -Config "$(wslpath -w "$(realpath -e -- "${NOTES_CONFIG-/etc/dotfiles/notes.json}")")" \
  < /run/secrets/notes/restic_password
```

登録済みなら上書きせずに止まります。Windows を入れ直して以前のファイルが残っているときや、restic の鍵と sops の値を更新したときだけ、`-File backup/set-password.ps1` の後に `-Replace` を付けてください。これは Windows 側の登録を入れ替えるだけで、リポジトリの鍵は変えません。

## 確かめ方

以下の例は、`bash notes prepare` で restic を配置した後、このリポジトリのルートから Windows の PowerShell 7 で実行します。`$config` には設定ファイルの Windows パスを指定します。例では `tools` の中の配置済みの写しを使います。配置を変えたときは、古い写しを使わず `bash notes doctor` で一致を確認してください。

```powershell
$config = 'D:\NotesTools\notes.json'
& .\backup\check.ps1 -Config $config
```

タグ `notes` が付いた最新の世代を開き、[同期プロファイル](../sync/notes.prf)にあるすべての Vault に `.obsidian` と、その外（`.trash` を除く）に Markdown のノートがあることを確認します。Vault の過不足やリンクがあれば失敗します。ファイルの一覧を調べるだけで、本文は読みません。

保存した PC のパスは世代の記録から取得するので、新しい PC の `notes` は元と違っても構いません。成功すると世代の ID の先頭 8 文字とパスが表示されます。ロックやキャッシュは作りません。

## 復元

### 新しい PC にすべての Vault を戻す

Obsidian を閉じ、同期とバックアップのタスクを登録する前に実行します。`D:\Notes` が既にある場合は、空でも復元しません。`-WhatIf` で復元元と復元先を確認してから、同じコマンドから `-WhatIf` を外して実行します。

```powershell
& .\backup\restore.ps1 -Config $config -Source Restic -WhatIf
```

- `-Source Restic` は、上の確認に通った世代の Vault を復元します。プラグイン本体、設定、画面の状態も、保存されていれば戻ります。実行時に `restic restore --verify` で復元したファイルの内容を照合します。`-WhatIf` ではファイルを取り出しません。
- `-Source Drive` は、設定の `drive` から同期対象だけをコピーします。`workspace.json` や書庫の book-props の接続情報など、プロファイルの `ignore` に該当するものは写しません。復元後に端末ごとの接続を設定し直してください。

実行時は、親フォルダーがなければ作成し、復元先の隣に作業用フォルダーを作ります。取り出したファイルが上の検査に通ってから、作業用フォルダーを `D:\Notes` に移します。同期もタスクの登録もしません。途中で PC が停止した場合は、再実行する前に `D:\Notes` と、隣に残っている `.notes-restore-…` の内容を確認してください。

### 一部のノートだけを戻す

既存の `D:\Notes` に復元データを重ねると、その変更がスマホにも伝わります。最新の世代なら、別の未作成のフォルダーを指定して取り出し、必要なノートだけを選んでください。

```powershell
& .\backup\restore.ps1 -Config $config -Source Restic -Notes D:\Notes-Recovered
```

古い世代は WSL から選べます。`snapshots` で ID を確認し、次の例の `ID` と置き換えます。

```bash
repo=/mnt/e/NotesBackups/restic-notes
key=/run/secrets/notes/restic_password
nix shell nixpkgs#restic -c restic -r "$repo" --password-file "$key" --no-lock snapshots --tag notes
target=$(mktemp -d) && nix shell nixpkgs#restic -c restic -r "$repo" --password-file "$key" \
  --no-lock restore ID:/D/Notes --target "$target" --verify
printf '%s\n' "$target"
```

Windows の絶対パス `D:\Notes` は、[restic の保存形式](https://github.com/restic/restic/blob/v0.19.1/internal/archiver/tree_test.go)では `/D/Notes` になります。[`ID:/D/Notes` と範囲を指定](https://restic.readthedocs.io/en/stable/050_restore.html)したので、表示されたフォルダーの直下に各 Vault が並びます。

## 自動バックアップ

タスク「Notes restic バックアップ」が `backup.ps1` を Windows PowerShell 5.1 で実行します。21 時に PC が止まっていれば、次の起動時に実行します。結果は `D:\NotesTools\restic\last-run.log` に毎回上書きします。

`.trash` を除いて保存し、保存した世代が[復元前の検査](#確かめ方)に通ってから `notes` タグを付けます。その後、日ごと 7、週ごと 4、月ごと 6 世代を残し、`forget --prune` で整理します。

検査に通らなかった場合や、一部のファイルを読めなかった場合（[restic の終了コード 3](https://restic.readthedocs.io/en/stable/075_scripting.html#exit-codes)）は古い世代を整理しません。`notes-pending` の世代は自動復元や整理の対象外です。過去には一部しか読めなかった世代にも `notes` タグが付いています。必要なノートが見当たらない場合は、さらに前の世代も確認してください。
