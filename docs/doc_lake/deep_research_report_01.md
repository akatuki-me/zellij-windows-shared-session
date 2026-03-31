# WindowsネイティブでiPhoneから“ターミナル同期”するための設計・実装ガイド

## 参照元

| 種別 | 値 |
| --- | --- |
| 参照元URL | なし（ローカルファイル） |
| 原本ファイル | deep_research_report_01.md |
| 原本SHA256 | FCBA4ABB4484F76D8AD4FA9E7ED45B12D63C9C261B3ACB2A73DF68C149193548 |
| 取得日 | 2026-03-30 |
| 取得方法 | local |
| op_id | op_20260330_190945__zellij_context_ingest_research_bundle |
| batch_id | batch_20260330__zellij_terminal_sync_research_bundle |
| 理解更新op_id | op_20260330_192800__zellij_context_understanding_bundle |
| メディア構成 | テキスト主体、比較表1点、実装手順節、LLM引用マーカー多数、画像マーカー4件 |
| 取得時損失 | なし |
| 変換時除外 | 実装コマンド列と引用マーカー列は要点へ圧縮 |

---

## 理解メモ

| 項目 | 内容 | 確度 |
| --- | --- | --- |
| 文書の役割 | Zellij 第一候補の deep research 出力 | 高 |
| 推奨構成 | `OpenSSH + Zellij + Termius` を骨格にし、外部到達は ZeroTier を第一候補に置く | 高 |
| リスク認識 | Zellij の Windows 対応は新しく、環境差分リスクを明示している | 高 |
| helper条件 | local window 可視化は Zellij 本体ではなく周辺自動化の設計課題として残している（※この文書は helper 具体設計を含まない。具体案は `sync_environment_design` が持つ） | 中 |
| Source Artifact | `cite` / `image` 系の LLM 出力マーカーを多数含む | 高 |
| 後工程入力 | Zellij 推し、ZeroTier 推し、Web client 代替案の整理元として有用 | 高 |
| 実プロジェクト着地 | Zellij 採用は本文書の推奨と一致。ただしネットワーク層は ZeroTier ではなく Tailscale が採用され、broker による SSH→デスクトップ仲介が追加された | 高 |

## 概要

deep research 形式の長文ガイド。推奨構成は `OpenSSH + Zellij + Termius` を骨格にし、外部到達は ZeroTier を第一候補、ngrok を検証用代替とする。Windows ネイティブ対応した Zellij を同期レイヤの主役として扱う。

## エグゼクティブサマリ

- Windows ネイティブで iPhone から同じ terminal work state へ戻る設計は可能
- 接続レイヤと同期レイヤを分離し、接続は OpenSSH、同期は Zellij に任せる
- iPhone クライアントは Termius、外部到達は ZeroTier を優先する

## 推奨構成

| 層 | 推奨 |
| --- | --- |
| 接続 | OpenSSH Server |
| 既定シェル | PowerShell |
| 同期レイヤ | Zellij |
| ネットワーク | LAN 直または ZeroTier、必要時のみ ngrok |
| モバイル | Termius |

## Zellij を第一候補にする理由

- Windows サポートが入ったばかりだが、session 管理、復元、複数クライアント対応が整理されている
- 同時接続や read-only 的な運用まで見据えられる
- Web client や HTTPS attach という拡張余地を持つ

## 比較の整理

- OpenSSH + Zellij: 推奨案
- OpenSSH + tmux on MSYS2 / Cygwin: 代替案
- OpenSSH のみ / PowerShell remoting のみ: 同期要件には不足
- RDP: GUI セッション継続としては使えるが、ターミナル同期の本筋ではない
- Zellij Web Client: Termius 前提を崩せるなら強い代替

## 実装と運用で重視している点

- Windows 側で OpenSSH Server を有効化し、PowerShell を既定シェルに設定する
- 非管理者ユーザーと鍵認証を基本にする
- Zellij の `list-sessions` / `attach` / resurrection を運用の中心に置く
- Termius 側は鍵認証、Jump Host、Port Forwarding を構成候補として扱う
- Event Viewer や権限修復スクリプトを含め、運用手順まで書かれている

## 制約と留保

- Zellij の Windows ネイティブ対応は新しく、環境差分リスクがある
- local window 可視化は Zellij 本体ではなく、ビューアや周辺自動化側の設計課題
- `Termius 必須` を維持すると Web client の利点は一部しか使えない

## 後続比較のために残すポイント

- ネットワーク推奨は ZeroTier
- session 本体は Zellij、Windows Terminal は viewer 的立場
- 安定性の不確実性を認めた上で、なお Zellij を第一候補としている

## Source Artifact

- 原文には `citeturn...` と `iturn...` のような LLM 出力マーカーが含まれる
- 画像マーカーは 4 件あり、実画像ファイルそのものは原文に埋め込まれていない
- 比較表、実装コマンド、ログ確認手順が多く、Phase 3 で要件比較表へ再利用しやすい

## ExtractMap

| lake内セクション | 抽出先WH | 抽出内容 |
| --- | --- | --- |
| 推奨構成 | wh_decision__adopt_zellij_over_psmux.md | Zellij 第一候補の判断根拠 |
| Zellij を第一候補にする理由 | wh_decision__adopt_zellij_over_psmux.md | AI CLI 互換性と Windows native の重視点 |
| 比較の整理 | wh_entity__zellij_windows_session_observations.md | session layer / terminal layer の整理 |
| 実装と運用で重視している点 | wh_decision__tailscale_open_ssh_connectivity.md | overlay / SSH 比較の履歴（ZeroTier 案を含む） |
| 制約と留保 | （未WH化） | 時点依存の比較留保として lake に保持 |
