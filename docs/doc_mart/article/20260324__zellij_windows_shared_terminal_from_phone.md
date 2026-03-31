# Windowsでもスマホでターミナルを使いたい

> この記事はAIエージェントの支援により作成されていますが、投稿者がすべての文章をレビューして内容を把握・修正しています。

---

「ただしMacに限る」と言われてきた我々Windows。なんでや。わしらが何したっちゅうねん。
まあいいよ。Windowsを見捨てないツールがある限り頑張ろう。

## 結論：この構成がいい

先に完成形を見せます。

[構成図: アーキテクチャ概要 — docs/architecture.svg]

PCで作業して、電車に乗って、iPhoneで同じセッションの続きをやる。家に着いたらPCで再び同じ画面。これが Windows + PowerShell + Zellij で実現できます。

[PC と iPhone で同じ Zellij セッションを表示している様子]

## 要件：こんなわがままを満たしたい

- PCとiPhoneから**同じターミナル作業状態を継続**したい
- AI CLI（Claude Code / Codex / Gemini / Cursor Agent）が**全部動く**こと
- SSH接続が切れても**Zellijセッションが生き残る**こと（iOSのバックグラウンド制限でSSH接続自体は切れるが、Zellijセッションはサーバー側で維持される）
- **通常のOpenSSH over Tailscale**で完結すること（Tailscale SSHではない。インターネット公開しない）
- **Windows native**で動くこと（WSLに逃げない）

> **前提**: Windows側のOpenSSH Serverで公開鍵認証・パスワード無効化・AllowUsers制限が設定済みであること。Tailscaleによるファイアウォール制限も前提としています。

## なぜ Zellij か

最初に試したのは **psmux**（Windows native な tmux 互換）でした。セッション共有はできたのですが、psmuxが注入する `TMUX` / `TMUX_PANE` 環境変数が原因で、**AI CLIが4つ全滅**しました。各CLIがヘッドレス環境やプロキシ経由と誤検出し、起動を拒否します。unsetラッパーも試しましたが、検出ロジックが複合的で完全な回避には至りませんでした。

**WSL + tmux** は王道ですが、AI CLIがWindows側にインストールされているため、PATH・ファイルシステム統合の問題が生まれます。

**Zellij** は v0.44.0 で Windows native 対応が入りました。`ZELLIJ` / `ZELLIJ_SESSION_NAME` という独自の環境変数を使い、AI CLIはこれを検出しません。4つ全部が正常動作。これが決め手です。

## 設定方法と独自スクリプト

スクリプト一式と導入手順はリポジトリにまとめています。
**https://github.com/akatuki-me/zellij-windows-shared-session**

`Install-ZellijSharedSession.ps1` を 1 回実行すると、スクリプト配置・config 配置・Profile.ps1 更新・broker タスク登録をまとめて行います。手動配置のフォールバック手順も README に記載しています。

Zellij 単体では「PC と SSH の両方から同じランチャーで入る」「スマホから作ったセッションに PC でも入れる」という要件を満たせません。そこで共通ランチャーとセッション作成ブローカーという独自レイヤーを入れています。各スクリプトの役割はリポジトリの [スクリプト概要](https://github.com/akatuki-me/zellij-windows-shared-session#スクリプト概要) を参照してください。

ここでは記事固有のポイントだけ書きます。

### config.kdl の設計意図

[config.kdl](https://github.com/akatuki-me/zellij-windows-shared-session/blob/main/config.kdl) の各設定には、PC/スマホ共有に特化した理由があります。

**default_mode "locked"** — Zellij のキーバインドを普段は無効にします。Termius や PowerShell のキー操作と衝突するのを防ぐためです。`Ctrl+G` でロック解除、`Ctrl+S` でスクロールモードに直接入れます。

**mouse_mode true** — これは重要です。false にすると、PCの2本指スクロールがエスケープシーケンスとして PowerShell に流れ込み、クリップボードの内容がプロンプトに貼り付けられるという恐怖の現象が起きます。

**on_force_close "detach"** — Zellijのデフォルトも detach ですが、明示的に固定しています。SSH が切断されてもセッションを殺さず detach します。

**mirror_session false** — PC とスマホが同じセッションに接続したとき、それぞれ独立したタブ操作ができます。ただし同じペインを見ている場合、画面サイズは小さい方に合わせられます（これは制約として後述します）。

**simplified_ui true** / **pane_frames false** — スマホの狭い画面で UI の占有面積を最小化します。

### Named Pipe ACL とブローカー

Windows の named pipe には ACL があり、SSH ログオンセッションで作成した pipe にデスクトップセッションからアクセスできません。**同じユーザーなのに。** つまりスマホから新規セッションを作ると、PC から入れないセッションができてしまいます。

対策として、PC のデスクトップセッションで常駐するブローカーを入れました。スマホから「このセッション作って」とリクエストすると、ブローカーがデスクトップ権限で作成します。デスクトップ権限で作られた pipe は双方向アクセス可能です。**ブローカーはログオン時に自動起動している必要があります。**

[ランチャーメニューの表示]

[Termius から SSH 接続してセッションに入った様子]

## 苦労ポイントと回避策

### 1. SSH から作ったセッションに PC から入れない

**問題**: スマホ（SSH）で新規セッションを作ると、PC からそのセッションに attach しようとしてハングする。逆方向（PC で作成 → スマホ attach）は問題なし。

**原因**: Windows の named pipe ACL が、SSH ログオンセッションとデスクトップセッションで異なります。同じユーザーでも、ログオンの種類（対話 / SSH / サービス）によって pipe のアクセス権が変わります。

**回避策**: デスクトップセッションで常駐するブローカーが、SSH からのリクエストを受けてセッションを作成します。デスクトップ権限で作られた pipe は双方向アクセス可能です。

### 2. スクロールで入力暴走

**問題**: PC で 2 本指スクロールすると、プロンプトにクリップボードの内容が流し込まれて画面が崩壊する。

**原因**: `mouse_mode false` の状態では、マウスイベントが Zellij を素通りしてエスケープシーケンスとして PowerShell に到達します。

**回避策**: `mouse_mode true` に変更。Zellij がマウスイベントをキャプチャし、正しくスクロールとして処理します。

## 検証環境

**OS**: Windows 11 Pro / **Shell**: PowerShell 7.6.0 / **Zellij**: v0.44.0 / **Terminal**: Windows Terminal / **iPhone**: Termius over Tailscale

**AI CLI 動作確認**:
- **Claude Code** v2.1.81 — 正常起動
- **Codex** v0.116.0 — 正常起動
- **Gemini CLI** v0.34.0 — OAuth認証成功
- **Cursor Agent** v2026.03.20 — 正常起動

## まとめ

Zellij様々ですわ。これのおかげで実現できた。

OpenClawに見られるように、エージェントはハードウェアや環境から解放されることで真価を発揮すると考えてます。人間のそばに、またはもっと遠くへ。

スマホにいる必要があるし、家はどこでもいいけど一貫性（セッション）は維持していないと都合がよろしくない。

まあ、この要求も過渡期のものではあるんだろうけど。

もっと言うなら今回向き合った問題のほとんどはOSの機能不足によるものであり、それは全時代のOSの設計思想が想像つかないAIの進化が起きているということなんだろう。

そろそろモデルプロバイダが新しいOSでも出してくるんじゃないでしょうか。TUIメインってのもなんかおかしいですし、もっと一般ユーザー向けのインターフェースで出てくるような気がしてます。

以上。

---

*カバー画像生成プロンプト（5:2）:*

> A wide cinematic illustration (5:2 aspect ratio) showing a split scene: on the left, a glowing Windows desktop with a terminal window displaying green text on a dark background; on the right, a hand holding a smartphone showing the exact same terminal session. Between them, translucent data streams connect the two screens through a dark, minimal background. The style is flat vector art with a dark navy and teal color palette, subtle grid lines suggesting a network. No text, no logos, no UI chrome details — just the concept of seamless session continuity between desktop and phone.

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 結論：この構成がいい | wh_entity__windows_shared_terminal_acceptance.md | PC / iPhone で同じセッションを継続する完成形イメージ |
| 要件：こんなわがままを満たしたい | wh_decision__tailscale_open_ssh_connectivity.md | 通常 OpenSSH over Tailscale の採用側説明 |
| なぜ Zellij か | wh_decision__adopt_zellij_over_psmux.md | psmux 棄却と Zellij 採用の理由 |
| config.kdl の設計意図 | wh_entity__zellij_windows_session_observations.md | `mouse_mode` / `mirror_session` / `on_force_close` などの観測前提 |
| Named Pipe ACL とブローカー | wh_decision__direct_symmetric_control_plane.md | broker 必須説明の historical branch |
| 苦労ポイントと回避策 | wh_entity__zellij_windows_session_observations.md | 初期に観測された問題と回避策 |
| まとめ | （未還元） | 記事向け結語であり、正規知識としては他 section に包含 |
