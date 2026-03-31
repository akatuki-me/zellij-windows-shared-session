## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | entity |
| カノニカル名 | Windows共有ターミナル受入条件 |
| 別名 | Windows/iPhone shared terminal acceptance, 受入核 |
| 統合元（doc_lake） | - [lake: requirements_prompt_zellij](../doc_lake/requirements_prompt_zellij.md)<br>- [lake: windows_native_only_is_insufficient_helper_required](../doc_lake/windows_native_only_is_insufficient_helper_required.md)<br>- [lake: windows_native_terminal_session_persistence_remote_sync_research_report](../doc_lake/windows_native_terminal_session_persistence_remote_sync_research_report.md)<br>- [lake: windows_iphone_terminal_sync_environment_design](../doc_lake/windows_iphone_terminal_sync_environment_design.md)<br>- [lake: zellij_agent_session_resume_reframing_note](../doc_lake/zellij_agent_session_resume_reframing_note.md) |
| 統合元（doc_mart） | - [mart: 20260324__zellij_windows_shared_terminal_from_phone](../doc_mart/article/20260324__zellij_windows_shared_terminal_from_phone.md)<br>- [mart: 20260326__zellij_req_code_map__CursorComposer](../doc_mart/session/20260326__zellij_req_code_map__CursorComposer.md)<br>- [mart: 20260326__zellij_req_func_trace__ClaudeCode](../doc_mart/session/20260326__zellij_req_func_trace__ClaudeCode.md)<br>- [mart: 20260326__zellij_shared_session_static_requirement_mapping__Codex](../doc_mart/session/20260326__zellij_shared_session_static_requirement_mapping__Codex.md)<br>- [mart: 20260330__v2_handoff_concurrent_attach_verification](../doc_mart/session/20260330__v2_handoff_concurrent_attach_verification.md) |
| 作成日 | 2026-03-30 |
| 更新日 | 2026-03-31 |
| op_id | op_20260330_204500__zellij_context_build_wh_from_lake_mart |

---

## 概要

本プロジェクトの受入核は「Windows ローカルに存在する PowerShell ベースの作業状態へ、PC と iPhone の両方から戻れること」である。helper や broker は実装候補であって、受入条件そのものではない。

## 現在の受入核

- セッション本体は Windows ローカルに存在する
- Windows native を前提とし、WSL へ逃がさない
- 既定シェルは PowerShell を優先する
- PC と iPhone の両方から同じセッション名へ入れることを重視する
- 「同じセッションへの復帰」は必須要件として扱う
- セッションを見失わず、孤児化させないことを重視する

## 受入シナリオの解釈

- PC は home client、iPhone は thin client という前提が最も多くの文書で共有されている
- ただし入力起点は PC に固定されず、iPhone 側から一覧取得・新規作成・接続・削除できることも要件に含まれる
- 「ローカルに対応ウィンドウが自動で生える」は初期調査では強い要望として現れたが、後続文書では受入核よりも実装手段寄りの論点へ下がっている
- 同時 attach は現状 degraded（画面幅が小さい端末に引っ張られる）。基本運用は handoff（一方が操作し、もう一方は後から attach）を前提とする
- V2 検証（2026-03-30）で実機確認: PC 幅 113 → スマホ同時 attach で 46 に縮小、detach で即座に 113 に復元。`mirror_session false` は同一ペインの幅縮小を防がない
- 後続の再定義メモでは、受入核を「共有ターミナル」ではなく「Windows 上の同じ agent 文脈へ PC / iPhone から戻れること」と読む branch も成立している
- その branch では local window 可視化や live shell 継続は受入核ではなく、手段側または non-goal に下がる

## 受入と手段の分離

- agent continuity / shell continuity の切り分けは `wh_decision__separate_agent_and_shell_continuity.md`
- multiplexer の選定は `wh_decision__adopt_zellij_over_psmux.md`
- control plane の対称性は `wh_decision__direct_symmetric_control_plane.md`
- 接続経路は `wh_decision__tailscale_open_ssh_connectivity.md`
- SSH 切断時の live 維持 / 復帰は `wh_decision__ssh_disconnect_recovery_policy.md`

## 歴史的に強かったが現在は手段側へ移った論点

- helper / broker を使って local window 可視化を保証する案
- Windows Terminal の window を同期対象とみなす表現
- broker を acceptance の一部とみなす説明

## ChangeLog

- 2026-03-30: 初版作成。lake 6 件と mart 11 件から受入核だけを分離して正規化
- 2026-03-30: 同時 attach は degraded、handoff 基本運用を受入解釈に追記
- 2026-03-30: V2 検証結果を還元。同時 attach 時の幅縮小（113→46）と detach 後の即時復元を実機確認
- 2026-03-31: resume-first 再定義メモを還元。受入核を agent 文脈復帰へ寄せる代替 branch を追記
