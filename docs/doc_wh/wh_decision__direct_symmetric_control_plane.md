## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | decision |
| カノニカル名 | Direct-symmetric control plane |
| 別名 | brokerless control plane, direct symmetric |
| 統合元（doc_lake） | - [lake: windows_native_only_is_insufficient_helper_required](../doc_lake/windows_native_only_is_insufficient_helper_required.md)<br>- [lake: windows_iphone_terminal_sync_environment_design](../doc_lake/windows_iphone_terminal_sync_environment_design.md)<br>- [lake: windows_native_terminal_session_persistence_remote_sync_research_report](../doc_lake/windows_native_terminal_session_persistence_remote_sync_research_report.md) |
| 統合元（doc_mart） | - [mart: 20260324__zellij_windows_shared_terminal_from_phone](../doc_mart/article/20260324__zellij_windows_shared_terminal_from_phone.md)<br>- [mart: 20260324__zellij_windows_native_shared_session_poc](../doc_mart/session/20260324__zellij_windows_native_shared_session_poc.md)<br>- [mart: 20260326__zellij_req_code_map__CursorComposer](../doc_mart/session/20260326__zellij_req_code_map__CursorComposer.md)<br>- [mart: 20260326__zellij_req_func_trace__ClaudeCode](../doc_mart/session/20260326__zellij_req_func_trace__ClaudeCode.md)<br>- [mart: 20260326__zellij_shared_session_static_requirement_mapping__Codex](../doc_mart/session/20260326__zellij_shared_session_static_requirement_mapping__Codex.md) |
| 作成日 | 2026-03-30 |
| 更新日 | 2026-03-30 |
| op_id | op_20260330_204500__zellij_context_build_wh_from_lake_mart |

---

## 判断

現在の target control plane は broker 集約ではなく direct-symmetric とする。PC / SSH とも同じ `ZELLIJ_SOCKET_DIR` を見て direct `list/create/delete/attach` へ寄せる。

## 根拠

- `PHONE-02`: SSH direct `list-sessions` が `main` を返した
- `PHONE-04`: SSH direct `create + attach` は手動経路で成立した
- `PHONE-05`: SSH direct `delete-session --force` が成立した
- broker 必須仮説の前提だった named pipe ACL 問題は、同一ユーザー条件では成立しなかった

## 適用条件

- 同一ユーザーで PC と SSH を使う
- `ZELLIJ_SOCKET_DIR` が固定されている
- 接続経路は `wh_decision__tailscale_open_ssh_connectivity.md` の前提に従う

## Superseded・矛盾履歴

- article / PoC は broker を acceptance に近い形で説明した
- 初期分析では broker-centerd target や broker version 管理が強く議論された
- PHONE-02/04/05 後は broker 必須説明を historical branch として扱う

## 実装整合メモ

- repo の実装・README は broker 前提をまだ多く含む可能性がある
- 本 decision は現行 target knowledge であり、実装追随の完了を意味しない

## 未検証の補強手段（lake 由来）

- lake の設計書に `schtasks` / `wt.exe -w 0 new-tab` で local Windows Terminal にタブを追加する IPC 案がある
- broker 廃止後も、PC home client の自動 attach（ログオン時に default session へ自動接続）の実装手段として転用可能性がある
- これは broker の代替ではなく、direct-symmetric を維持したまま「PC 側の常時 attach」を自動化する補助手段
- 未検証。必要性は `wh_decision__ssh_disconnect_recovery_policy.md` の B（PC home 前提）を運用で保証したい場合に発生する

## ChangeLog

- 2026-03-30: 初版作成。broker 必須仮説を superseded 化し、direct-symmetric を正規化
- 2026-03-30: lake 由来の helper 自動化手段（schtasks / wt.exe IPC）を未検証の補強手段として追記
