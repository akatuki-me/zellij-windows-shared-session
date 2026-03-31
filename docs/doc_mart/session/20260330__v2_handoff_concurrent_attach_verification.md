# V2: 同時 attach の挙動裁定と handoff 運用の確認

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| op_id | op_20260330__v2_handoff_concurrent_attach_verification |
| traceability | weak |
| ref_wh | なし |
| date | 2026-03-30 |

---

## 目的

`config.kdl` のコメント（`mirror_session false` で互いに干渉しない）と、README / WH acceptance（小さい端末に引っ張られる degraded）の間の食い違いを実機で裁定する。

## 前提条件

- テスト session `main` は現行 `config.kdl`（`mirror_session false`、最終更新 2026-03-24）で新規作成
- 古いセッション 3 件（`main`, `home`, `reattach-test`）は事前に全削除してクリーン状態から開始
- PC: Windows Terminal 最大化
- スマホ: iPhone Termius、Tailscale 経由 SSH

## 測定結果

| 条件 | PC 側 `$Host.UI.RawUI.WindowSize.Width` | 判定 |
| --- | --- | --- |
| PC 単独 (before) | 113 | baseline |
| PC + スマホ同時 attach（同一 tab / 同一 pane） | **46** | **degraded: 113 → 46** |
| スマホ detach 後 (after) | **113** | **完全復元** |

## 裁定

- `mirror_session false` は同一ペインの幅縮小を**防がない**
- `config.kdl` のコメントは不正確。README / WH の「小さい端末に引っ張られる」が正しい
- 同時 attach（同一 pane）で PC 幅が 113 → 46 に縮小（約 59% 減）
- スマホが detach すれば PC 幅は即座に復元する
- handoff 運用（片方が detach してから他方が attach）なら degraded は発生しない

## 判定

**V2 PASS。** handoff を基本運用とする WH acceptance entity の記述は妥当。同時 attach は実用上 degraded であり、config 設定では回避できない。

## 備考

- `mirror_session false` の効果は「各クライアントが独立したタブ/ペインレイアウトを持てる」ことであり、「同一ペインの幅が独立する」ことではない（仮: zellij の設計として、同一ペインは接続中の全クライアントの最小幅に制約される）
- スマホが別タブに移動した場合の回復テストは未実施（detach で回復することが確認されたため、優先度を下げた）

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 測定結果 | wh_entity__windows_shared_terminal_acceptance.md | 同時 attach 時の幅縮小（113→46）と detach 後即時復元の実機確認 |
| 測定結果 | wh_entity__zellij_windows_session_observations.md | mirror_session false の実際の効果と同一ペイン幅制約の観測 |
| 裁定 | wh_entity__windows_shared_terminal_acceptance.md | handoff 基本運用の妥当性確認 |
| 裁定 | wh_decision__separate_agent_and_shell_continuity.md | same live session 同時操作より sequential handoff を基本運用とする補強 |
| 備考 | （未還元） | mirror_session false の推定メカニズムは仮説段階のため保留 |
