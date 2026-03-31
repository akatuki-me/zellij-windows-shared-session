# Windows ネイティブ環境におけるターミナルセッション永続化・リモート同期ソリューション調査レポート

## 参照元

| 種別 | 値 |
| --- | --- |
| 参照元URL | なし（ローカルファイル） |
| 原本ファイル | windows_native_terminal_session_persistence_remote_sync_research_report.md |
| 原本SHA256 | 6569237DA1F4B612A7D879B446FD5F25EA21641E9C69974C63E7D682C6308AC7 |
| 取得日 | 2026-03-30 |
| 取得方法 | local |
| op_id | op_20260330_190945__zellij_context_ingest_research_bundle |
| batch_id | batch_20260330__zellij_terminal_sync_research_bundle |
| 理解更新op_id | op_20260330_192800__zellij_context_understanding_bundle |
| メディア構成 | テキスト主体、構成要素表1点、脚注参照7件 |
| 取得時損失 | なし |
| 変換時除外 | 逐語説明と脚注URL一覧は要点へ圧縮 |

---

## 理解メモ

| 項目 | 内容 | 確度 |
| --- | --- | --- |
| 文書の役割 | psmux 第一候補の外部調査レポート | 高 |
| 推奨構成 | `OpenSSH Server + psmux + Windows Terminal + Termius + Tailscale` を推す | 高 |
| 純正構成評価 | Windows Terminal と PowerShell remoting 単体では対話端末の永続化に不足と判断している | 高 |
| helper条件 | スマホ起点 session を local window に自動可視化するには helper が必要 | 高 |
| 代替案 | Zellij は代替候補だが、本文の主推薦ではない | 高 |
| ネットワーク層 | Tailscale 推奨 | 高 |
| 実プロジェクト着地 | psmux 第一候補は採用されず Zellij が選定された。Tailscale 推奨はそのまま採用。「条件付きで可能」の条件（helper 必要）は broker として実装された | 高 |

## 概要

Windows ネイティブ環境で iPhone とローカル PC 間のターミナルセッションを双方向共有できるかを調べたレポート。結論は「条件付きで可能」で、第一候補として `psmux + OpenSSH Server + Tailscale + Termius` を推す。

## 主結論

- コア要件は成立する
- ただし同期対象は Windows Terminal のウィンドウではなく、PC 上に常駐する terminal session として捉える必要がある
- ローカル / モバイルで同じセッションに attach / detach するモデルなら、中核要件は満たせる

## 推奨構成

| 層 | 推奨 |
| --- | --- |
| セッション本体 | psmux |
| リモート接続 | OpenSSH for Windows |
| ネットワーク | Tailscale |
| iPhone クライアント | Termius |
| ローカル UI | Windows Terminal |

### psmux を第一候補にする理由

- Windows ネイティブ multiplexer として紹介されている
- attach / detach と named session の運用が前提化されている
- PowerShell / Windows Terminal / cmd.exe で使える前提で書かれている

## 成立するユーザーストーリー

- PC で `psmux new-session -s work` して作業開始
- デタッチまたはウィンドウを閉じてもセッションはバックグラウンドに残る
- iPhone から SSH 接続し、`psmux attach -t work` で同じ状態へ復帰する
- iPhone で立ち上げた `dev` セッションを翌日 PC から attach して引き継ぐ

## 制約

- Windows Terminal 自体はウィンドウ位置やタブ構成の復元はできても、ペインの中身を保持しない
- PowerShell remoting 単体では tmux 的な対話端末の永続化にならない
- 「スマホから作ったセッションに対応するローカル window が自動で出る」は stock 構成では難しい
- 自動 window 化を満たすには、ログオン中ユーザー session で動く helper が別途必要になる

## 代替案

- Zellij 0.44.0 を代替候補として紹介
- HTTPS attach や browser client、session resurrection は強い
- ただし Windows 対応が新しく、現時点では psmux を第一候補としている

## 後続比較のために残すポイント

- ネットワーク推奨は Tailscale
- Windows 純正だけでは足りず、multiplexer が必要という立場
- helper なしでは「ローカルに窓が生える」要件を満たさない

## Source Artifact

- 原文末尾に脚注 `[1]` から `[7]` と URL 群がある
- 原文は外部調査レポートとしての文体を持つが、本 lake では推奨構成と制約を中心に圧縮した

## ExtractMap

| lake内セクション | 抽出先WH | 抽出内容 |
| --- | --- | --- |
| 主結論 | wh_entity__windows_shared_terminal_acceptance.md | Windows 純正だけでは不足し、session ベースで考えるべきという認識 |
| 推奨構成 | wh_decision__tailscale_open_ssh_connectivity.md | Tailscale を含む第一候補構成の履歴 |
| 成立するユーザーストーリー | wh_entity__windows_shared_terminal_acceptance.md | PC / iPhone 双方向の継続シナリオ |
| 制約 | wh_decision__direct_symmetric_control_plane.md | helper / local window 必要論の historical constraint |
| 代替案 | （未WH化） | 他スタック比較として lake に保持 |
