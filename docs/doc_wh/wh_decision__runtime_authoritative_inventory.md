## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | decision |
| カノニカル名 | Runtime authoritative inventory |
| 別名 | runtime truth, launcher_state demotion |
| 統合元（doc_lake） | - [lake: requirements_prompt_zellij](../doc_lake/requirements_prompt_zellij.md)<br>- [lake: windows_iphone_terminal_sync_environment_design](../doc_lake/windows_iphone_terminal_sync_environment_design.md) |
| 統合元（doc_mart） | - [mart: 20260326__zellij_req_code_map__CursorComposer](../doc_mart/session/20260326__zellij_req_code_map__CursorComposer.md)<br>- [mart: 20260326__zellij_req_func_trace__ClaudeCode](../doc_mart/session/20260326__zellij_req_func_trace__ClaudeCode.md)<br>- [mart: 20260326__zellij_shared_session_static_requirement_mapping__Codex](../doc_mart/session/20260326__zellij_shared_session_static_requirement_mapping__Codex.md) |
| 作成日 | 2026-03-30 |
| 更新日 | 2026-03-30 |
| op_id | op_20260330_204500__zellij_context_build_wh_from_lake_mart |

---

## 判断

セッション在否の正本は runtime とし、`launcher_state.json` は正本から降格する。inventory 失敗時は stale state を暗黙に正本へ戻さず、明示エラーとして扱う。

## 根拠

- `launcher_state.json` と runtime の乖離が複数文書で観測されている
- launcher の複雑さの多くは managed / foreign / anomaly と state repair に由来する
- 後続文書では runtime 正本化と state 移行許容が合意済みの target として扱われている

## 適用条件

- session 一覧の表示
- delete 対象の決定
- restore / recreate 判定時の truth source

## Superseded・矛盾履歴

- 初期実装は `launcher_state.json` を managed session の正本として扱った
- 後続分析では `runtime truth` が複数回提案され、ユーザーも state 移行を許容している

## 実装整合メモ

- 現行実装はまだ state 依存の inventory / repair / bootstrap を多く持つ
- runtime 正本化は target decision であり、既存 UX の移行手順まではこの WH で固定しない

## ChangeLog

- 2026-03-30: 初版作成。state/runtime の責務境界だけを decision として切り出し
