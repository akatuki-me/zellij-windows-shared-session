## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | decision |
| カノニカル名 | Tailscale + OpenSSH 接続方針 |
| 別名 | tailscale overlay, open ssh over tailscale |
| 統合元（doc_lake） | - [lake: windows_native_terminal_session_persistence_remote_sync_research_report](../doc_lake/windows_native_terminal_session_persistence_remote_sync_research_report.md)<br>- [lake: windows_native_only_is_insufficient_helper_required](../doc_lake/windows_native_only_is_insufficient_helper_required.md)<br>- [lake: windows_iphone_terminal_sync_environment_design](../doc_lake/windows_iphone_terminal_sync_environment_design.md)<br>- [lake: deep_research_report_01](../doc_lake/deep_research_report_01.md) |
| 統合元（doc_mart） | - [mart: 20260324__zellij_windows_shared_terminal_from_phone](../doc_mart/article/20260324__zellij_windows_shared_terminal_from_phone.md)<br>- [mart: 20260324__zellij_windows_native_shared_session_poc](../doc_mart/session/20260324__zellij_windows_native_shared_session_poc.md) |
| 作成日 | 2026-03-30 |
| 更新日 | 2026-03-30 |
| op_id | op_20260330_204500__zellij_context_build_wh_from_lake_mart |

---

## 判断

接続経路は Tailscale 上の通常 OpenSSH を採用する。Tailscale SSH は使わない。

## 根拠

- 初期調査から overlay VPN 案が優勢だった
- 公開記事と PoC は最終形として `通常の OpenSSH over Tailscale` を明示している
- Windows server side の制約を踏まえても、Tailscale 上の通常 OpenSSH の方が説明と運用が一貫している

## 適用条件

- iPhone 側は thin client として接続する
- Windows 側では OpenSSH Server を前提とする
- インターネットへ SSH を直接公開しない

## Superseded・矛盾履歴

- deep research では ZeroTier が第一候補として出た
- 設計書では Tailscale / Cloudflare Tunnel など複数の overlay/tunnel が比較された
- 現在の公開・実装文脈では Tailscale が採用側、ZeroTier は比較履歴側に回る

## 実装整合メモ

- connection method は broker 要否と独立の decision として管理する
- repo 記事は `Tailscale SSH` ではなく `通常 OpenSSH over Tailscale` である点を明示している

## ChangeLog

- 2026-03-30: 初版作成。network overlay の着地点を独立 decision として固定
