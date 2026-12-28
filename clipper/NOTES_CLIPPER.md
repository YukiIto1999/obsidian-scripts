# Notes Clipper

公式 [Obsidian Web Clipper](https://github.com/obsidianmd/obsidian-clipper) 1.7.1（commit `c2fbae9645332ecf8d05dcf281483693b5054213`）を元にした、Windows の Vivaldi（Chromium）向けローカル拡張です。[MIT ライセンス](LICENSE)のもとで改変しています。ストアには配布しません。

ツールバーのアイコンを 1 回クリックすると、ポップアップが開いて Obsidian への送信まで自動で進みます。ポップアップの「送信しました」は、ブラウザから Obsidian へ URI を渡した時点の表示で、ファイルが保存されたことの確認ではありません。

| 状態 | 保存先 | テンプレート |
|---|---|---|
| ページ上の文字列を選択している | Vault `言葉` / フォルダ `収集` | 言葉 |
| 選択していない | Vault `記事` / フォルダ `保存` | 記事 |

- 保存先は選択の有無だけで決まります。前回使った Vault、URL トリガー、テンプレート／Vault の手動切り替えは使いません。
- 送信は、ページ抽出とテンプレート適用がすべて終わってから 1 回だけ行います。待ち時間の固定タイマーは使いません。
- 選択は、DOM を変更する処理（shadow DOM の展開）より前に読み取ります。
- AI Interpreter は使いません。「学習」への登録など、保存以外の自動処理はありません。
- 抽出・テンプレート・YAML・Obsidian URI は公式のコードをそのまま使います。

## 保存されるノート

ファイル名は `<タイトルまたは選択文字列(Windows で使えない文字を除去、80 文字まで)> YYYYMMDD-HHmmss.md` です。テンプレートの動作は `create` で、上書きはしません。同名ファイルがあれば Obsidian が番号を付け足します。

記事（`記事/保存`）:

```yaml
---
type: "article"
title: "…"
source: "…"
author: "…"
saved: 2026-10-22T14:30:12+09:00
status: "unread"
tags:
description: "…"
image: "…"
---
（記事本文の Markdown）
```

言葉（`言葉/収集`）:

```yaml
---
type: "word"
phrase: "選択した文字列（1 行にまとめたもの）"
source_title: "…"
source: "…"
saved: 2026-10-22T14:30:12+09:00
tags:
---
> 選択した内容（Markdown の引用）

出典: ページタイトル
<ページ URL>
```

`tags` は空で保存します。値がない項目は `key:` になります。

記事の分類規則は、記事Vaultの `記事の分類.md` を正本とします。
拡張は内容による自動分類を行わず、新規記事は `記事一覧.base` の「分類待ち」に表示されます。

`source_title` と本文の「出典」には、抽出したページタイトルをそのまま使います。
サイト別の名前補正は行いません。

## ビルドと読み込み

WSL のこのディレクトリで、nixpkgs の Node 24 を使ってビルドします。`package-lock.json` は `package.json` と同期してあるので、`npm ci` で同じ依存がそろいます。

```bash
nix shell nixpkgs#nodejs_24 -c bash -c 'npm ci && npm run build:chrome'
```

出力は `dist` と `builds/notes-clipper-1.7.1-chrome.zip` です。2026-11-28 にこの手順でビルドした `dist` は、それまで Vivaldi が読み込んでいた `D:\NotesTools\Clipper\dist` と全 62 ファイルが一致しました。

リポジトリの直下で `install.ps1` を実行すると、`dist` が `D:\NotesTools\Clipper\dist` へ配置されます。Vivaldi はこのフォルダを「パッケージ化されていない拡張機能」として読み込んでいるので、配置した後に `vivaldi://extensions` で Notes Clipper を再読み込みします。新しい PC では、デベロッパーモードをオンにして「パッケージ化されていない拡張機能を読み込む」から同じフォルダを選びます。

## 公式の更新の取り込み

公式のコードをそのまま取り込んだ commit（「公式 Obsidian Web Clipper 1.7.1 の取り込み」）と、改造を当てた commit（「Notes Clipper の改造の適用」）を分けてあります。改造の差分は、この 2 つの commit の間の `clipper/` の差分です。新しい版を取り込むときは、公式の新しい版をそのまま取り込む commit を作ってから、この差分を当て直します。

## 前提

- Obsidian の Vault 名は `記事` と `言葉`（Vault のフォルダ名）に一致している必要があります。名前を変える場合は、設定画面で各テンプレートの Vault を変更してください。
- 最初の送信で、ブラウザが `obsidian://` を開く確認を出します。拒否した場合はファイルが作られませんが、ポップアップが「送信しました」と表示する可能性があります（未検証）。「常に許可」を選ぶと以後は確認が出ません。
- 本文は、公式の既定どおりクリップボード経由で Obsidian に渡します。送信のたびにクリップボードの内容が置き換わります。

## 設定画面

公式の設定画面をそのまま使えます。内蔵テンプレート（`記事`、`言葉`）は編集できます。「Reset default template」で 2 つとも初期状態に戻ります。テンプレートを削除しても、次に開いたときに 2 つとも復元されます。

テンプレートで使える追加変数: `{{selectionText}}`、`{{phrase}}`、`{{selectionQuote}}`、`{{phraseName}}`、`{{titleName}}`、`{{noteStamp}}`。

## 公式からの変更点

- 追加: `src/core/direct-capture.ts`（1 クリック保存）、`src/utils/capture.ts`（内蔵テンプレートと追加変数）
- `src/content.ts`: 選択を `flattenShadowDom()` の前に読み取り、`selectionText` も返す。`<input>`／`<textarea>` 内の選択も扱う
- `src/popup.html`、`src/core/popup.ts`: ツールバーのポップアップを送信状況の表示に置き換え。`side-panel.html` は埋め込み iframe（Reader 内を含む）用の公式の手動 UI として残す
- `src/manifest.chrome.json`、`src/background.ts`: `side_panel` の宣言、`sidePanel` 権限、コンテキストメニューの「サイドパネルを開く」を削除（Vivaldi がツールバーのクリックで `default_popup` より側面パネルを優先して開くため）
- `src/utils/obsidian-note-creator.ts`: Obsidian URL の送信完了を待つ
- `src/utils/shared.ts`、`src/utils/string-utils.ts`: YAML の二重引用符内で `\` と改行をエスケープ（`C:\dir` や複数行の選択でも YAML が壊れない）
- `src/managers/template-manager.ts`: 内蔵テンプレートの補充。`author` は文字列、`saved` は日時型
- `src/utils/storage-utils.ts`: Vault の初期値（保管・記事・言葉・学習）。開き方は常にポップアップ
- `src/background.ts`、`src/manifest.chrome.json`、`src/utils/hotkeys.ts`: `quick_clip` コマンドを削除（500ms タイマーで保存を起動していたため）
- 設定画面: 「保存動作」「開き方」を削除（1 クリック保存と両立しないため）
- 名称: Notes Clipper、バージョン 1.7.1.1

## 既知の制限

- 選択がフレーム内にあってトップフレームから読めない場合は、記事として送らず、エラーを表示して止まります（フレームにフォーカスがあり、トップフレームに選択がないとき）。全フレームへの注入や権限の追加はしていません。
- 再読み込み前から開いているページの古い content script は選択を返せないため、エラーを表示して止まります。ページを再読み込みしてください。
- 画像ファイルは保存しません。本文と `image` は元の URL のままです（添付フォルダは使いません）。
- `http` / `https` のページが対象です。`chrome://`、拡張機能ページ、ストアのページは保存できません。`file://` は未検証です。
- 同じ秒に同じタイトルで保存した場合は、Obsidian が名前に番号を付けます（上書きはしません）。
- 更新は、ビルドして配置し、読み込み直します。
- Firefox／Safari／CLI／API のビルドは保守していません。

## ライセンス

公式の MIT License を `LICENSE` に保存しています（Copyright (c) 2024 Obsidian）。変更部分も同じ条件で扱います。
