# Vault の設定

各 Vault の `.obsidian` のうち、自分で決めた設定を `vaults/<Vault 名>/` に写して、変更の履歴を残します。Vault の設定は同期でスマホにも複製されますが、変更の前の状態には戻せないためです。正本は Vault 側で、ここは記録です。

## 写すもの

| 写すもの | 写さないもの |
|---|---|
| `.obsidian` 直下の JSON（コアプラグイン、外観、テンプレート、プロパティの型など） | `workspace*.json`（Obsidian が開くたびに書き換える画面の状態） |
| `plugins/<id>/manifest.json`（入れているプラグインと版） | `plugins/<id>/main.js`、`styles.css`（プラグイン本体） |
| `plugins/<id>/data.json`（プラグインの設定） | |
| `snippets/*.css`（自分で書いた CSS） | |

プラグインの設定に API key などの値が入っていると、`capture.ps1` は写さずに止まります。

## 写し方

Obsidian で設定を変えたら、Windows 側で `capture.ps1` を実行し、差分を見て commit します。Vault 側で消えた設定は、ここからも消えます。

```powershell
$repo = '\\wsl.localhost\NixOS\home\nixos\environment\obsidian-scripts'
pwsh -NoProfile -ExecutionPolicy Bypass -File "$repo\vaults\capture.ps1"
```

## 戻し方

1. 各 Vault の `manifest.json` の版で、プラグインを入れます。book-props も、ほかのコミュニティ プラグインと同じく Obsidian の設定（コミュニティ プラグイン → 閲覧）から入れます。決まった版を入れるときは、その版の [GitHub の Release](https://github.com/YukiIto1999/book-props/releases) の `main.js` と `manifest.json` を使います。
2. Obsidian を閉じてから、`vaults/<Vault 名>/` の中身を `D:\Notes\<Vault 名>\.obsidian` へ写し、Obsidian を開き直します。

book-props の `data.json` には、ブラウザー拡張との接続の情報（`grant`）が入っています。接続はやり直しになるので、戻した後に book-props の設定から接続し直します。
