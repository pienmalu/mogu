# Mogu

Dock とメニューバーから開ける個人用のメモアプリである（macOS 14 以降、Apple Silicon 対象）。ノートは `.md` ファイルとして保存し、推敲と議事録の要約はローカルの Gemma 4、議事録の文字起こしはローカルの speech.cpp で行う。使い方と構成は README.md を参照する。

- ビルドは `./scripts/build-app.sh`（`--install` を付けると `~/Applications` に配置する）、テストは `./scripts/test.sh`、UI の描画確認は `./tools/render.sh build/shots --window`（出力された PNG で確認する）で行う
- SwiftPM は使わず `swiftc` で直接ビルドする。`-target arm64-apple-macosx14.0` を維持し、macOS 14 に存在しない API は使わない。外部ライブラリは追加しない
- 本文テキストの管理主体は NSTextView とし、SwiftUI から本文を書き戻さない。日本語の変換中（`hasMarkedText`）は装飾の更新も保存も行わない
- 本文の文字列自体は変更せず、見た目だけを装飾して描画する（コピー時にプレーンな Markdown のままにするため）。`isRichText = false` を維持する。Markdown 記号の非表示や、•・チェックボックスとしての描画は、`BlockLayoutManager` でグリフの表示だけを差し替える
- 議事録の文字起こしと要約もエディタ経由でノートへ挿入し、⌘Z で元に戻せるようにする（裏でファイルを直接書き換えない）。録音中の一時データはキャッシュに保存する
- ノートの内容を破損させない。ファイルを開いただけでは書き込まず、frontmatter、BOM、改行コードを維持する。外部からの変更は上書きしない。削除時はゴミ箱へ移動する。保存処理のテストは一時ディレクトリ内でのみ実行する
- 推敲に使う llama-server は利用時のみ起動し、127.0.0.1 でのみ待ち受ける。文字起こしの speech プロセスも録音中のみ起動する。テキストも音声も Mac の外部には送信しない。インターネットへ接続するのは `scripts/setup.sh` のみとする
- llama.cpp のバージョン（`setup.sh` の `LLAMA_TAG`）を更新するときは、`./tools/try-rewrite.sh` で E2B と E4B の両方の推敲を確認してから変更する。speech.cpp のバージョン（`SPEECH_VERSION`）は `./tools/try-meeting.sh` で確認してから変更する
- macOS 14.2 以降の API（システム音声の取得）は `#available` で分岐し、macOS 14.0 でもマイク音声のみで動作するようにする
- アイコンの元データは `Resources/AppIcon.svg`（16・32pt 用は `AppIcon-small.svg`）であり、`./tools/render-app-icon.sh` で PNG と icns を生成する。Poko と Mogu のアイコンは同じ飴のもち（墨色の背景、左上からの光、共通の輪郭と質感）をベースとし、姿勢・表情・色だけを変える（Poko は青色で浮いており、目を開けて口を丸くし、頭上に粒がある。Mogu は杏色で座っており、目を細めてもぐもぐ噛んでいる）。デザインを変更するときは 2 つをそろえ、無断で差し替えない
- `AppController` の `mainWindow`・`meeting`・`server`・`editor`・`open(_:showingWindow:)`・`startMeeting(showingWindow:)`・`toggleOverlay`、`MainWindow` の `isOverlay`・`showWithoutActivating()`、`MeetingSession` の `onUtterance`・`onSpeech`・`onDiagnostic`・`caption` は、このアプリに機能を追加した拡張ビルド（`App.swift` を別のエントリーポイントに差し替え、ソースコードを一緒にコンパイルする構成）から参照できるように公開している。Mogu 単体で使っていなくても、アクセス制限を強めたり名前を変更したりしない
- コメントとメッセージは日本語で書き、利用者が後から自分で手を加えられる単純な構成を維持する
- Claude Code のサンドボックス環境では Metal、`iconutil`、Chrome が動作せず、`.atomic` オプション付きの書き込みも拒否される。テスト、推敲、文字起こし、UI の描画確認、アイコン生成はサンドボックス外で実行する
- `main` ブランチは上流（inseven/thoughts）のまま保ち、作業は `personal` ブランチで行う
