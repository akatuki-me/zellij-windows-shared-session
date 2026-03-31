# agent session resume 前提への再定義メモ

## 参照元

| 種別 | 値 |
| --- | --- |
| 参照元URL | なし（ローカルファイル） |
| 原本ファイル | はい。この前提に置き換えると、設計はかなり筋がよくなります。.txt |
| inboxファイル | zellij_agent_session_resume_reframing_note.txt |
| 原本SHA256 | 833D2A7DD1A111D59DF054DAD32717A50CEF5F2BBB0A772E77156D9CC603DC55 |
| 取得日 | 2026-03-31 |
| 取得方法 | local |
| op_id | op_20260331_103230__zellij_context_ingest_agent_resume_reframing_note |
| batch_id | batch_20260331__zellij_agent_resume_reframing_note |
| 理解更新op_id | op_20260331_103451__zellij_context_understanding_agent_resume_reframing_note |
| メディア構成 | テキスト主体、脚注4点、公式ドキュメント参照あり |
| 取得時損失 | なし |
| 変換時除外 | 脚注URL一覧と逐語的叙述は要点へ圧縮 |

---

## 理解メモ

| 項目 | 内容 | 確度 |
| --- | --- | --- |
| 文書の役割 | zellij ランチャー設計の要求核を `terminal同期` から `agent session handoff` へ移すための短い再定義メモ | 確定 |
| 主たる効能 | sequential handoff 前提なら、Windows OpenSSH + PowerShell + 各 CLI の resume で要件の大部分を軽量化できる | 確定 |
| 非対象 | live shell process、環境変数、REPL、port forward、background job、ローカル window 可視化はこの方式だけでは引き継がれない | 確定 |
| 適合する運用 | `PCで開始 -> スマホでresume -> PCで再resume` のような会話文脈の受け渡しには向く | 確定 |
| 向かない運用 | 同一 live session を phone / PC から同時に触る、または shell state 自体を保持する用途には向かない | 確定 |
| ツール差 | 現時点の確認では Claude と Codex は resume 導線が強く、Cursor も chatId 指定で再開可能。Gemini は `/chat save|resume <tag>` と project scope の影響が比較的大きい | 確定 |
| 実測補正 | Gemini については原文が示唆する `UUIDをそのまま渡して再開` よりも、ローカル help と公式 docs では `latest / index / tag` 系導線の方が確認しやすかった | 確定 |
| 主要分岐 | `agent continuity で十分か` と `shell continuity も must か` が今後の設計分岐で、Yes/No により zellij を縮退させるか残すかが決まる | 確定 |
| 実プロジェクトへの含意 | zellij repo の launcher / broker / helper は shell continuity や local window 可視化を扱う資産として残る一方、本メモはそれらを non-goal 化できる条件を定義する | 確定 |

## 概要

zellij / tmux 系による terminal 同期を主軸にするのではなく、Windows 上の各 AI CLI が持つ `resume` / `continue` / `remote control` 機能を前提に、スマホ側は SSH 経由で PowerShell に入り、agent session を再開する方式へ再定義するメモ。

## 文書の役割

- zellij ランチャー設計の前提を見直すための短い判断メモ
- 「terminal 同期」から「agent 文脈の再開」へ要件の核を移す提案
- multiplexer を完全否定するのではなく、agent continuity と shell continuity を切り分けるための比較材料

## 主要主張

- Claude Code / Codex CLI / Gemini CLI には公式の session 再開手段があり、Windows OpenSSH + PowerShell と組み合わせれば、iPhone / PC のどちらからでも同じ agent 文脈へ戻る構成が成立する
- 管理単位は `window` や `terminal process` ではなく、`agent種別 + workspace path + session ID` に変わる
- 本音の要件が「agent の文脈が途切れず再開できればよい」であれば、tmux / psmux / zellij を同期の主役に置く必要性はかなり下がる

## 再定義後の Means

- Windows 側本体は OpenSSH Server + PowerShell
- モバイル側は iPhone 上の SSH クライアント
- 各 agent の再開手段を session catalog で管理する
- catalog の最小単位は `title / agent / workspace / session ID`
- generic multiplexer は「会話継続」ではなく「live shell 継続」が必要な場合だけ残す

## この方式で満たしやすい点

- PC / iPhone のどちらからでも同じ workspace の同じ agent session を再開できる
- 複数セッションを並行に持てる
- Windows ネイティブ、PowerShell 優先、WSL なしの条件に合う
- zellij launcher / broker / helper の複雑さを削減できる

## この方式だけでは満たさない点

- live terminal process の再接続
- 一時環境変数、`cd` 状態、REPL、port forward、background job の継続
- 「スマホから作った session に対して PC 側に local window が自然に現れる」挙動
- same live session への多面同時接続

## agent continuity と shell continuity の分離

- 再開できる主対象は transcript、plan history、approvals、instruction context などの agent 側文脈
- 再開しにくい主対象は shell process 自体と、その周辺の runtime state
- したがって、要件を満たすために必要なのがどちらかを先に固定しないと、resume 方式と multiplexer 方式を比較できない

## 本メモが出している DP

- DP1: 同期対象は agent 文脈だけで足りるか
- DP2: 同一 session への同時接続は必要か
- DP3: スマホ起点 session を PC 側 local window へ自動可視化する要件はまだ must か
- DP4: session persistence はローカル保存である必要があるか

## 既存 zellij 実装との関係

- 既存 repo は broker、launcher、home client、auto-attach などで「shell continuity」寄りの要件も部分的に扱っている
- 本メモは、その一部を non-goal 化し、`agent resume first` へ寄せると設計が軽くなると主張している
- そのため、repo の今後の判断としては「resume first へ寄せて zellij を縮退させるか」「shell continuity を残して multiplexer を維持するか」の分岐点を作る文書と見なせる

## Unknown / 制約

- 同一 live session への多面同時接続性はツールごとの差が大きい
- Claude は remote control という product-specific 機能がある一方、generic な cross-tool 同期とは別物
- 本文でも Unknown として、Claude の session persistence 保存先詳細や multi-surface 同時接続の扱いを残している

## Source Artifact

- 原文は「根拠 / 推論 / 結論 / DP / 確信度」の順で書かれた短文メモ
- Claude / Codex / Gemini / Microsoft Learn の脚注参照がある
- 末尾に Unknown と確信度 87% が明示されている

## ExtractMap

| lake内セクション | 抽出先WH | 抽出内容 |
| --- | --- | --- |
| 主要主張 | wh_decision__separate_agent_and_shell_continuity.md | `agent continuity` を同期対象に再定義する branch |
| 再定義後の Means | wh_decision__separate_agent_and_shell_continuity.md | OpenSSH + PowerShell + per-agent resume + session catalog |
| この方式だけでは満たさない点 | wh_entity__windows_shared_terminal_acceptance.md | live shell / local window 可視化を受入核から切り離す条件 |
| 本メモが出している DP | wh_decision__separate_agent_and_shell_continuity.md | shell continuity を残すかどうかの主要分岐 |
| 既存 zellij 実装との関係 | wh_decision__adopt_zellij_over_psmux.md | multiplexer 選定 decision が条件付きになること |
