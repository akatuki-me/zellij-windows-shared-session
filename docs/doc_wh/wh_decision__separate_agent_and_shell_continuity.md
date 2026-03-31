## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | decision |
| カノニカル名 | Agent continuity / shell continuity 分離 |
| 別名 | agent resume first, separate agent and shell continuity |
| 統合元（doc_lake） | - [lake: requirements_prompt_zellij](../doc_lake/requirements_prompt_zellij.md)<br>- [lake: zellij_agent_session_resume_reframing_note](../doc_lake/zellij_agent_session_resume_reframing_note.md) |
| 統合元（doc_mart） | - [mart: 20260330__v1_pc_home_auto_attach_verification](../doc_mart/session/20260330__v1_pc_home_auto_attach_verification.md)<br>- [mart: 20260330__v2_handoff_concurrent_attach_verification](../doc_mart/session/20260330__v2_handoff_concurrent_attach_verification.md) |
| 作成日 | 2026-03-31 |
| 更新日 | 2026-03-31 |
| op_id | op_20260331_103620__zellij_context_build_resume_first_wh |

---

## 判断

要件解釈では `agent continuity` と `shell continuity` を分離して扱う。前者だけが必要なら、Windows OpenSSH + PowerShell + 各 AI CLI の `resume` / `continue` を第一候補とし、multiplexer は optional とする。

## 根拠

- 後続 lake メモは、同期対象を `terminal process` ではなく `agent種別 + workspace path + session ID` に再定義している
- V2 検証では、同一 pane の同時 attach は degraded であり、常時同一 live terminal を複数端末で触る運用コストが高い
- V1 検証では、PC home client + smartphone thin client の sequential handoff 前提が成立している
- このため、ユーザー価値の核が「同じ agent 文脈へ戻れること」で足りるなら、shared terminal 専用の helper / broker / local window 可視化を must にしなくてよい

## 適用条件

- `PCで開始 -> スマホでresume -> PCで再resume` のような sequential handoff を許容する
- live shell process、環境変数、REPL、background job の継続を must にしない
- 「スマホから作った session に対して PC 側 local window が自然に現れる」を must にしない
- cross-tool な共通運用を優先し、Claude 専用 remote control のみには寄せない

## Superseded・矛盾履歴

- 初期要件と初期調査では、Windows Terminal window や multiplexer session を同期対象の中心に置いていた
- zellij launcher / broker / home client の設計は、shell continuity と local window 可視化を in-scope に残す branch として依然有効
- 本 decision は zellij 実装を無効化するものではなく、「何を must とみなすか」を切り分けるための正規化である

## 実装整合メモ

- 現在の repo は zellij 中心の shell continuity branch を主に実装している
- 本 decision を採る場合でも、既存 repo の検証資産は `shell continuity を残した場合の追加コスト` を示す比較材料として有用
- `wh_decision__adopt_zellij_over_psmux.md`、`wh_decision__direct_symmetric_control_plane.md`、`wh_decision__ssh_disconnect_recovery_policy.md` は、multiplexer / shell continuity を in-scope に残す場合の条件付き decision として読む

## ChangeLog

- 2026-03-31: 初版作成。新規 lake メモと V1/V2 実機検証を踏まえ、resume-first branch と shell continuity branch の切り分けを正規化
