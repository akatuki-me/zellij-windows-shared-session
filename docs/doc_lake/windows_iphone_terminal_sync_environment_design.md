# Windows環境におけるネイティブターミナルセッションの完全同期とマルチデバイス間ハンドオフのアーキテクチャ設計

## 参照元

| 種別 | 値 |
| --- | --- |
| 参照元URL | なし（ローカルファイル） |
| 原本ファイル | windows_iphone_terminal_sync_environment_design.md |
| 原本SHA256 | 1179260A1F342B20EF59FE128CB9AFEFF63B4B62E8A2AA9510ACD1E5AC6C4940 |
| 取得日 | 2026-03-30 |
| 取得方法 | local |
| op_id | op_20260330_190945__zellij_context_ingest_research_bundle |
| batch_id | batch_20260330__zellij_terminal_sync_research_bundle |
| 理解更新op_id | op_20260330_192800__zellij_context_understanding_bundle |
| メディア構成 | テキスト主体、比較表1点、コード例複数、引用文献一覧、LLM引用マーカー多数 |
| 取得時損失 | なし |
| 変換時除外 | 長い引用文献一覧と逐語的な叙述は要点へ圧縮 |

---

## 理解メモ

| 項目 | 内容 | 確度 |
| --- | --- | --- |
| 文書の役割 | psmux / Zellij 両論併記の統合設計書 | 高 |
| 技術基盤 | ConPTY を基盤に、OpenSSH と multiplexer を組み合わせる設計 | 高 |
| 推奨の傾き | UX 同質性なら psmux、multiplayer / HTTPS attach なら Zellij と比較している | 高 |
| helper条件 | `schtasks` や `wt.exe -w 0` を使った local window 可視化案が具体的 | 高 |
| ネットワーク層 | Tailscale / Cloudflare Tunnels など overlay / tunnel 系を推奨 | 高 |
| Source Artifact | `citeturn...` 系マーカー、コード例、長い引用文献一覧を含む | 高 |
| 実プロジェクト着地 | helper/bridge の設計方向（schtasks / wt.exe IPC）は broker + launcher として実装された。psmux ではなく Zellij が採用され、ネットワーク層は Tailscale に確定。本文書の ConPTY 解説と Session 0/1 分離の分析は採用構成でも前提知識として有効 | 高 |

## 概要

Windows ネイティブ terminal sync を、ConPTY、multiplexer、OpenSSH、ローカル GUI 可視化、Claude Code 的な remote control 体験まで含めてアーキテクチャとして整理した長文設計書。psmux と Zellij を比較しつつ、孤児化回避のための helper / bridge まで踏み込んでいる。

## 技術基盤

- Windows 側の土台は ConPTY
- Windows ネイティブで tmux 的機能を成立させる前提として、ConPTY が VT シーケンスの抽象化を担う
- PowerShell と terminal emulator の間を ConPTY が橋渡しする、という説明が核にある

## multiplexer 評価

### psmux

- tmux 互換を重視
- PowerShell / Windows Terminal / cmd.exe でのネイティブ運用を訴求
- 既存のターミナル挙動に近い体験を重視するなら有力

### Zellij

- マルチプレイヤー、独立カーソル、HTTPS attach を強みとする
- Windows ネイティブ対応が入った新しめの選択肢として位置付け

### 本文での立ち位置

- UX の同質性なら psmux が自然
- 視認性や multiplayer、HTTPS attach まで見るなら Zellij が強い
- どちらか一方へ完全固定せず、比較評価を残している

## 孤児化回避と local window 可視化

- SSH 経由で multiplexer session を作るだけでは、ローカル物理ディスプレイ上には window が出ない
- そのため Session 0 / 1 分離を跨ぐ GUI 可視化の仕組みが必要
- 候補として `schtasks` による GUI spawn と `wt.exe -w 0 new-tab ...` による既存 Windows Terminal への統合を説明している

## Claude Code 的体験への寄せ方

- ローカル PC に本体 session を置き、iPhone は remote viewer / operator とする考え方
- AI agent や長時間ビルドをローカルで走らせ、iPhone から進捗監視や承認だけ行う運用を具体的に描いている
- 「ヒューマン・イン・ザ・ループを場所制約から解放する」という説明がある

## モバイル UX

- Termius を前提に、VT シーケンス透過、OSC 52、修飾キー行との相性を整理している
- psmux / Zellij のステータスバーやペイン境界が iPhone 側でも再現されるという前提で、同質性を説明している

## ネットワークとセキュリティ

- OpenSSH Server + 公開鍵認証を基本にする
- 到達経路は Tailscale や Cloudflare Tunnels のようなオーバーレイ / トンネル層を推奨
- 機密コードを third-party relay に流さない設計として、OpenSSH ベースの直接暗号化を強調している

## シナリオ整理

- シナリオA: PC で始めた session を iPhone で引き継ぐ
- シナリオB: iPhone で session を初期化し、helper 経由で local Windows Terminal に可視化してから PC に戻る

## 後続比較のために残すポイント

- helper / bridge の説明が 6 本の中で最も具体的
- psmux と Zellij の両論併記で、実装イメージまで含む
- ネットワーク層は Tailscale / Cloudflare Tunnels といった overlay / tunnel 系を推す
- 引用文献が非常に多く、後で一次ソースの束として再利用しやすい

## Source Artifact

- 原文には `citeturn...` 系の LLM 引用マーカーが多数含まれる
- 比較表、PowerShell / schtasks / wt.exe のコード例、長い引用文献一覧がある
- 原文全体は設計書の文体だが、本 lake では意思決定に効く技術要素へ圧縮した

## ExtractMap

| lake内セクション | 抽出先WH | 抽出内容 |
| --- | --- | --- |
| 技術基盤 | wh_entity__windows_shared_terminal_acceptance.md | Windows local + thin client + PowerShell の前提 |
| multiplexer 評価 | wh_decision__adopt_zellij_over_psmux.md | psmux / Zellij 比較軸 |
| 孤児化回避と local window 可視化 | wh_decision__direct_symmetric_control_plane.md | helper / broker branch の履歴 |
| モバイル UX | wh_entity__windows_shared_terminal_acceptance.md | iPhone thin client 観点の UX 要件 |
| ネットワークとセキュリティ | wh_decision__tailscale_open_ssh_connectivity.md | overlay / tunnel 比較の履歴 |
| シナリオ整理 | wh_entity__windows_shared_terminal_acceptance.md | user story の整理 |
