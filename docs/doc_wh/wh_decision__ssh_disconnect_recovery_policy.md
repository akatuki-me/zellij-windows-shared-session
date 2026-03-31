## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | decision |
| カノニカル名 | SSH切断後のセッション継続・復帰方針 |
| 別名 | ssh disconnect recovery policy, session serialization policy |
| 統合元（doc_lake） | - [lake: requirements_prompt_zellij](../doc_lake/requirements_prompt_zellij.md)<br>- [lake: deep_research_report_01](../doc_lake/deep_research_report_01.md)<br>- [lake: windows_iphone_terminal_sync_environment_design](../doc_lake/windows_iphone_terminal_sync_environment_design.md) |
| 統合元（doc_mart） | - [mart: 20260324__zellij_windows_shared_terminal_from_phone](../doc_mart/article/20260324__zellij_windows_shared_terminal_from_phone.md)<br>- [mart: 20260326__zellij_req_code_map__CursorComposer](../doc_mart/session/20260326__zellij_req_code_map__CursorComposer.md)<br>- [mart: 20260326__zellij_req_func_trace__ClaudeCode](../doc_mart/session/20260326__zellij_req_func_trace__ClaudeCode.md)<br>- [mart: 20260326__zellij_shared_session_static_requirement_mapping__Codex](../doc_mart/session/20260326__zellij_shared_session_static_requirement_mapping__Codex.md)<br>- [mart: 20260330__v1_pc_home_auto_attach_verification](../doc_mart/session/20260330__v1_pc_home_auto_attach_verification.md) |
| 作成日 | 2026-03-30 |
| 更新日 | 2026-03-30（DP確定） |
| op_id | op_20260330_204500__zellij_context_build_wh_from_lake_mart |

---

## 判断

PC home client 前提で受ける。PC が主、スマホが従。PC が動いていなければ環境自体が存在しないため、スマホ単独切断時の session 消失は正しい挙動として許容する。`session_serialization true` は不要。

## 確定事実

- `PHONE-03` では、スマホが唯一の client の状態で SSH 切断すると session が消失した
- PC 側の `timeout` kill 相当では session が生存した
- `§12.13` では、PC client が attach 中の通常運用ではスマホ切断後も session が生存すると整理された
- V1 検証（2026-03-30）: AtLogOn タスクで PC home client を自動 attach した状態で、スマホ SSH 切断後も session 生存を**実機確認**

## 根拠

- PC が停止していれば環境そのものが無い。スマホ単独で session だけ残っても意味がない
- 通常運用では PC client が常時 attach → スマホ切断でも session 生存（§12.13 で実証）
- PC 正常終了時は `on_force_close "detach"` で session 生存（§12.9 で実証）
- 全 client 消失（PC もスマホも閉じた）時の消失は、環境不在と同義であり許容範囲

## 適用条件

- PC が home client として常時 attach する運用を前提とする
- スマホは thin client（接続・操作・監視用）として扱う
- `session_serialization true` は設定しない

## Superseded・矛盾履歴

- article は `on_force_close "detach"` で SSH 切断後も session が残る前提で記述していた → スマホ唯一 client 条件では PHONE-03 で覆った
- PHONE-03 後に `session_serialization true` が強く推奨された（CursorComposer U-SERIAL） → B 採用により **Superseded**
- Codex 稿は `DP-SESSION-SERIALIZATION` を open のまま残していた → B 採用により **Superseded**
- 論点A（復元ベース）は記録として残すが、current decision ではない

## 実装整合メモ

- `config.kdl` に `session_serialization true` を追加する必要はない
- 現行の `on_force_close "detach"` 設定は PC 正常終了時に機能するため維持
- launcher の `Open-DefaultSession` はセッション不在時に新規作成する設計であり、B の前提と整合する
- V1 で AtLogOn タスク（`ZellijHomeClient`）による PC home client 自動 attach を検証済み。ログオン時の初期 attach は自動化できるが、Windows Terminal タブ閉鎖時の self-heal は持たない

## ChangeLog

- 2026-03-30: 初版作成。`session_serialization` を固定せず、矛盾と未決 DP を露出
- 2026-03-30: DP確定。B（PC home client 前提）を採用。A（復元ベース）を Superseded に。ユーザー判断:「PCが止まってる時はそもそも環境が無い」
- 2026-03-30: V1 検証結果を還元。AtLogOn 自動 attach + スマホ切断後の session 生存を実機確認
