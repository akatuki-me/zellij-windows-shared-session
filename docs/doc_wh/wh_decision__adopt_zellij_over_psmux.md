## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | decision |
| カノニカル名 | Zellij採用 / psmux棄却 |
| 別名 | adopt zellij over psmux, multiplexer choice |
| 統合元（doc_lake） | - [lake: deep_research_report_01](../doc_lake/deep_research_report_01.md)<br>- [lake: windows_native_terminal_session_persistence_remote_sync_research_report](../doc_lake/windows_native_terminal_session_persistence_remote_sync_research_report.md)<br>- [lake: windows_native_only_is_insufficient_helper_required](../doc_lake/windows_native_only_is_insufficient_helper_required.md)<br>- [lake: core_requirements_feasible_but_sync_target_is_terminal_session](../doc_lake/core_requirements_feasible_but_sync_target_is_terminal_session.md)<br>- [lake: zellij_agent_session_resume_reframing_note](../doc_lake/zellij_agent_session_resume_reframing_note.md) |
| 統合元（doc_mart） | - [mart: 20260324__zellij_windows_shared_terminal_from_phone](../doc_mart/article/20260324__zellij_windows_shared_terminal_from_phone.md)<br>- [mart: 20260324__zellij_windows_native_shared_session_poc](../doc_mart/session/20260324__zellij_windows_native_shared_session_poc.md) |
| 作成日 | 2026-03-30 |
| 更新日 | 2026-03-31 |
| op_id | op_20260330_204500__zellij_context_build_wh_from_lake_mart |

---

## 判断

Windows native の共有ターミナル基盤が still 必要な場合は、psmux ではなく Zellij を採用する。

## 根拠

- psmux は `TMUX` / `TMUX_PANE` を注入し、Claude Code / Codex / Gemini / Cursor Agent を破綻させた
- Zellij は独自環境変数を使い、AI CLI 4 種との共存実績がある
- Windows native / PowerShell 優先 / WSL 回避という受入条件と整合する

## 適用条件

- セッション本体を Windows ローカルに置く
- AI CLI を同居させる
- multiplexer そのものが Windows native で動くことを要求する
- shell continuity / shared terminal を non-goal にしない

## Superseded・矛盾履歴

- 初期の lake 文書では psmux が第一候補だった
- psmux は helper / local window 可視化の論点では有力だったが、AI CLI 互換性で棄却された

## 実装整合メモ

- repo 公開記事と PoC 文書は既に Zellij 採用後の世界線を記録している
- broker や recovery の議論は別 decision で扱い、本 decision には混ぜない
- resume-first branch で multiplexer 自体が optional になる場合、本 decision は発火しない

## ChangeLog

- 2026-03-30: 初版作成。multiplexer 選定だけを切り出して固定
- 2026-03-31: resume-first 再定義メモを反映。Zellij 採用判断は multiplexer が still 必要な場合の条件付き decision と明記
