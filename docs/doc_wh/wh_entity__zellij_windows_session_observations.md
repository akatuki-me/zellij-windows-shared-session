## 参照元（統合）

| 種別 | 値 |
| --- | --- |
| kind | entity |
| カノニカル名 | Zellij Windows セッション観測 |
| 別名 | Windows session observations, runtime observations |
| 統合元（doc_lake） | - [lake: deep_research_report_01](../doc_lake/deep_research_report_01.md)<br>- [lake: windows_iphone_terminal_sync_environment_design](../doc_lake/windows_iphone_terminal_sync_environment_design.md)<br>- [lake: core_requirements_feasible_but_sync_target_is_terminal_session](../doc_lake/core_requirements_feasible_but_sync_target_is_terminal_session.md) |
| 統合元（doc_mart） | - [mart: 20260324__zellij_windows_shared_terminal_from_phone](../doc_mart/article/20260324__zellij_windows_shared_terminal_from_phone.md)<br>- [mart: 20260324__zellij_windows_native_shared_session_poc](../doc_mart/session/20260324__zellij_windows_native_shared_session_poc.md)<br>- [mart: 20260325__zellij_launcher_attach_hang_recovery_handoff](../doc_mart/session/20260325__zellij_launcher_attach_hang_recovery_handoff.md)<br>- [mart: 20260326__zellij_req_func_trace__ClaudeCode](../doc_mart/session/20260326__zellij_req_func_trace__ClaudeCode.md)<br>- [mart: 20260326__zellij_req_code_map__CursorComposer](../doc_mart/session/20260326__zellij_req_code_map__CursorComposer.md)<br>- [mart: 20260326__zellij_shared_session_static_requirement_mapping__Codex](../doc_mart/session/20260326__zellij_shared_session_static_requirement_mapping__Codex.md)<br>- [mart: 20260330__v2_handoff_concurrent_attach_verification](../doc_mart/session/20260330__v2_handoff_concurrent_attach_verification.md) |
| 作成日 | 2026-03-30 |
| 更新日 | 2026-03-30 |
| op_id | op_20260330_204500__zellij_context_build_wh_from_lake_mart |

---

## 概要

Windows native Zellij の振る舞いは「共有名前空間」「attach 健全性」「切断条件」の 3 軸で観測する必要がある。初期の broker 必須説明は、その後の PHONE 結果で一部覆っている。

## 確定観測

- `ZELLIJ_SOCKET_DIR` を固定しないと同一ユーザーでもセッション可視性が崩れる
- Zellij は `ZELLIJ` / `ZELLIJ_SESSION_NAME` を使い、AI CLI 4 種とは共存した
- psmux は `TMUX` / `TMUX_PANE` 注入により AI CLI を破綻させた
- `list-sessions`、`action`、`attach` は同じ健全性指標ではない
- `PHONE-02` により、同一ユーザーの SSH direct `list-sessions` は成立した。named pipe ACL は最終的なブロッカーではなかった

## 切断・終了パスの条件分岐

| 条件 | 結果 | 根拠 |
| --- | --- | --- |
| PC で `timeout` 相当の client kill | セッション生存 | `20260326__zellij_req_func_trace__ClaudeCode.md` §12.9 |
| スマホが唯一の client の状態で SSH 切断 | セッション消失 | `20260326__zellij_req_func_trace__ClaudeCode.md` §12.11 / `20260326__zellij_req_code_map__CursorComposer.md` PHONE-03 |
| PC client が attach 中の状態でスマホ切断 | セッション生存 | `20260326__zellij_req_func_trace__ClaudeCode.md` §12.13 |

## attach 健全性に関する観測

- `attach --create-background` の exit 0 は session 実在の証拠ではない
- `query-tab-names` 等の action 応答だけでは foreground attach の成功を保証できない
- Windows v0.44.0 では action path と attach path が乖離する半死状態が存在する
- `Start-Process -NoNewWindow` による probe は健全セッションでもハングするため、健全/半死の区別手段にならない（ClaudeCode DT-5b/5c、Codex C-5 で実証）
- `zellij watch` も `attach` と同じ IPC チャネルを使い、health check 代替にならない（ClaudeCode DT-3 で実証）
- 現行の運用回避: 直接 `& zellij attach` を実行し、ハング時は `Ctrl+C` → メニュー → `[r] repair` で対処
- 長期間放置したセッションは中のシェルプロセスが死に、attach しても TUI は表示されるがプロンプトが出ない状態になる。新規作成セッションでは発生しない（2026-03-30 検証で確認）

## 同時 attach に関する観測

- `mirror_session false` は各クライアントが独立したタブ/ペインレイアウトを持てるが、同一ペインの幅縮小は防がない
- V2 検証（2026-03-30）: PC（113桁）+ スマホ（約46桁相当）で同一ペインに同時 attach → PC 側が 46 に縮小。スマホ detach で即座に 113 に復元
- `config.kdl` コメントの「互いに干渉しない」は不正確。同一ペインを共有する限り、最小幅端末に制約される

## named pipe / broker に関する観測更新

- 初期 article / PoC は「SSH ログオンセッションとデスクトップセッションの named pipe ACL 差分」を broker 必須根拠として記述した
- 後続の PHONE-02 は、同一ユーザー + 固定 `ZELLIJ_SOCKET_DIR` 条件では SSH direct access が成立することを示した
- したがって broker 必須の説明は historical hypothesis として扱い、現在の観測事実には昇格させない

## 矛盾履歴

- 「SSH 切断でも `on_force_close \"detach\"` で session が残る」という article の説明は、スマホ単独 client 条件では PHONE-03 により覆った
- 「broker が named pipe ACL 回避に必須」という初期説明は、PHONE-02 後は覆った

## ChangeLog

- 2026-03-30: 初版作成。runtime 観測と historical hypothesis を分離
- 2026-03-30: attach 健全性観測を補完。probe/watch の失敗知と現行運用回避を追記
- 2026-03-30: V2 検証結果を還元。同時 attach 時の幅縮小観測と mirror_session false の実際の効果を追記
- 2026-03-30: 長期放置セッションのシェル死亡によるプロンプト不表示を観測・記録。新規セッションでは再現しないことを確認
