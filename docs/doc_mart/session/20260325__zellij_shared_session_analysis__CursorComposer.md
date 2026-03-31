# Zellij PC/スマホ共有セッション：静的解析・動的観察・公式調査・理想設計（CursorComposer）

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| agent | CursorComposer |
| op_id | op_20260325__zellij_shared_session_plan_impl |
| traceability | repo + 実行ログ |
| purpose | 計画書「Zellij PC/スマホ共有セッション：調査・検証・統合」に沿った doc_mart 記録（Phase A〜E）。Phase F は他ドキュメントとの突合済みの修正計画を末尾に記載。 |
| parallel_gate | **merged_20260326**（ClaudeCode / Codex 文書を突合済み。実装は未着手） |
| final_state | plan_ready（最終コード修正計画は Phase G。受入・Done は人間側） |
| ref_wh | なし |
| artifacts | `C:\Users\demo\zellij-windows-shared-session\`（Enter-ZellijSession.ps1, Start-ZellijBroker.ps1, README.md） |

---

## Phase A — 静的解析（コードベース）

### 正本パス

| パス | 役割 |
| --- | --- |
| `zellij-windows-shared-session/Enter-ZellijSession.ps1` | 共通ランチャー（PC/SSH） |
| `zellij-windows-shared-session/Start-ZellijBroker.ps1` | デスクトップ常駐 broker |
| `%USERPROFILE%\.local\share\zellij\` | `ZELLIJ_SOCKET_DIR`、launcher_state、contract メタデータ |
| `%USERPROFILE%\.local\share\zellij\broker\` | broker 用 `create-request.txt` / `create-response.txt` / pid / heartbeat |

### ランチャー主要コンポーネント（関数単位）

| 領域 | 関数 | 要点 |
| --- | --- | --- |
| タイムアウト実行 | `Invoke-ZellijWithTimeout` | `Start-Process` + stdout/stderr リダイレクト + `WaitForExit` |
| runtime 一覧 | `Get-RuntimeSessionNames` | **`$env:SSH_CONNECTION` 時は `Request-BrokerListSessions`（broker 経由）**。それ以外は直接 `list-sessions` |
| broker I/O | `Send-BrokerRequest`, `Ensure-BrokerRunning`, `Test-BrokerAlive` | ファイルベース req/res、`ZellijSessionBroker` タスク起動、heartbeat 30s |
| attach 前 health | `Test-ZellijSessionResponsive` | `zellij --session <name> action query-tab-names`。**SSH 分岐なし** → SSH ではローカル zellij を直接呼ぶ（named pipe ACL リスク） |
| attach 本体 | `Invoke-ZellijAttachWithWatchdog` | **PC**: probe（`Start-Process -NoNewWindow` + `WaitForExit`）→ 通過後 `& zellij attach`。**SSH**: probe **skip**、`& zellij attach` のみ |
| セッション作成 | `Start-ZellijRuntimeCreate` | SSH 時は `Request-BrokerCreateSession`（broker） |
| 削除 | `Remove-OneManagedSession` → `Invoke-ZellijControlCommand` | `kill-session` / `delete-session`。**broker 非経由** |
| 起動時 | メイン末尾 | `Test-BrokerAlive` / `Ensure-BrokerRunning`、メニューループ |

### 静的所見（DP 対応表）

| ID | 内容 | 根拠（コード） |
| --- | --- | --- |
| DP-BROKER-SCOPE | broker は **`list` / `create` のみ**実装。`action` / `delete` / `attach` 代理なし | `Start-ZellijBroker.ps1` の switch（list/create） |
| DP-SSH-HEALTHCHECK | SSH でも `Test-ZellijSessionResponsive` が直接 `Invoke-ZellijWithTimeout` | `Get-RuntimeSessionNames` は SSH で broker に切替えるが、`Test-ZellijSessionResponsive` に同様の分岐がない |
| DP-SSH-DELETE | SSH からの kill/delete が ACL で失敗しうる | `Invoke-ZellijControlCommand` は常にローカル zellij |
| DP-SSH-ATTACH | SSH では probe skip のため半死検出が PC と非対称。直接 attach の成否は実機依存 | `Invoke-ZellijAttachWithWatchdog` 内 `if ($env:SSH_CONNECTION)` |

### データフロー（概要）

```mermaid
flowchart LR
  subgraph desktop [Desktop_session]
    LauncherPC[Enter-ZellijSession]
    ZL[zellij.exe]
    LauncherPC --> ZL
  end
  subgraph sshpath [SSH_session]
    LauncherSSH[Enter-ZellijSession]
    BrokerIPC[broker_files]
  end
  subgraph broker [Broker_pwsh]
    Broker[Start-ZellijBroker]
    ZD[zellij_desktop]
    Broker --> ZD
  end
  LauncherSSH --> BrokerIPC
  BrokerIPC --> Broker
  LauncherSSH -->|"list_create"| Broker
  LauncherSSH -->|"health_delete_attach"| ZL
```

---

## Phase B — 動的観察チェックリスト（静的では不可）

| ID | 観察対象 | 理由 |
| --- | --- | --- |
| D1 | SSH から `[Enter]` で既定セッションへ attach | probe skip 後の実パス・ハングの有無 |
| D2 | SSH 上の attach 前 health（`action query-tab-names`） | ACL で失敗するか、誤って attach を止めないか |
| D3 | SSH から `[d]` による kill/delete と一覧更新 | `Invoke-ZellijControlCommand` の実効 |
| D4 | PC 側 probe + 本番 attach の安定性 | 半死検出と日常利用の両立（手動メニュー） |
| D5 | broker 停止・heartbeat 失敗・タスク失敗 | `Ensure-BrokerRunning` のフォールバック |

### スマホ／SSH 側（本ドキュメントでは懸案のみ）

- 上記 D1〜D3 は **Termius 等からの SSH** で実施が必要。本エージェント実行環境では **未実施**。
- ユーザー受入シナリオの「スマホ側メインテスト（PC とスマホを逆転）」は **未実施**。

---

## Phase C — 動的テスト（PC 限定・自動化できた範囲）

実施日時: 2026-03-25（UTC ベースのシェル出力）

### 環境スナップショット

| 項目 | 結果 |
| --- | --- |
| `zellij.exe` 存在 | True（`%USERPROFILE%\.local\bin\zellij.exe`） |
| バージョン | `zellij 0.44.0` |
| zellij プロセス | サーバー PID 例: 33180 |
| broker heartbeat | ファイルあり、時刻鮮度あり（例: `2026-03-25T14:58:06.8482728Z`） |
| `list-sessions --short --no-formatting` | `main` を確認 |
| `zellij --session main action query-tab-names` | `Tab #1`、exit code 0（デスクトップ経路での health 成功） |

### インタラクティブ受入シナリオ（手動要）

以下は **Windows Terminal + メニュー操作** が必要なため、本記録では **手順のみ確定**し、合否はユーザーまたは別セッションで記録する。

| ステップ | 操作 | 期待 |
| --- | --- | --- |
| PC-1 | ターミナルでランチャー → Enter → 既定 `main` | 同一セッションに入る |
| PC-2 | PC で新規セッション作成・識別用文字列入力 | 作成済み |
| PC-3 | 別ターミナルまたは同一ランチャーから当該セッションへ切替 | 入力が見える |
| PC-4 | `[d]` で当該セッション削除 | 一覧から消える |
| PC-5 | `[b]` bypass | 素の PowerShell |

**自動検証との差分**: Phase C のコマンドライン検証は **attach TUI 本体・メニュー分岐・複数端末同時** をカバーしない。

---

## Phase D — 公式ドキュメント調査（計画 → 結果）

調査日: 2026-03-25

### D-1 Zellij（User Guide）

| トピック | 出典 | 要点 |
| --- | --- | --- |
| `attach`, `list-sessions`, `kill-sessions` | [Commands - Zellij User Guide](https://zellij.dev/documentation/commands) | `attach [session-name]` は実行中セッションへ接続。`list-sessions` は実行中セッション名を列挙。`kill-sessions` で名前指定 kill。 |
| CLI アクション | [Zellij Action - CLI](https://zellij.dev/documentation/cli-actions)（参照） | `query-tab-names` 等は action 経由で非対話クエリ可能（ランチャーの health と整合） |

**本リポジトリとの関係**: `Test-ZellijSessionResponsive` は公式の `action query-tab-names` に相当する経路を使う。Zellij 側は **セッション名指定の action** をドキュメント上サポートしている前提。

### D-2 PowerShell `Start-Process`

| トピック | 出典 | 要点 |
| --- | --- | --- |
| `-NoNewWindow` | [Start-Process - Microsoft Learn](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/start-process?view=powershell-7.4) | 「現在のコンソールウィンドウで新しいプロセスを開始する」。**ConPTY をどう扱うかは本文に明示なし**。 |
| リダイレクト | 同上 | `-RedirectStandardOutput` / `-RedirectStandardError` と併用可能（`Invoke-ZellijWithTimeout` / broker の実装と一致） |

**補足**: 本プロジェクトの「`-NoNewWindow` では ConPTY が attach に不十分で即終了する」という観測は、**Microsoft Learn には直接の記載なし**（実装依存・実測ベース）。

### D-3 OpenSSH / Windows

| トピック | 出典 | 要点 |
| --- | --- | --- |
| Named pipe セキュリティ | [Named Pipe Security and Access Rights](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights) | パイプは作成時のセキュリティ記述子でアクセス制御。**ログオンセッション差による差異は一般的にありうる**（本プロジェクトの broker 動機と整合）。 |
| OpenSSH Server 設定 | [OpenSSH Server Configuration for Windows](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh_server_configuration) | サーバー全般設定。**Zellij IPC と named pipe の個別挙動は記載なし**。 |

### D-4 調査で確定しなかったこと（残リスク）

- Zellij が Windows で使う IPC（named pipe パス・ACL）の **公式に細部まで書かれた1ページ**は、User Guide のコマンド説明からは読み取れない。実装は **zellij ソース / issue** 側が補助線。

---

## Phase E — 理想実装・設計の提唱（仮説と検証の接続）

### E-1 broker の閉集合（DP-BROKER-SCOPE 叩き台）

**仮説**: SSH からデスクトップ権限が必要な操作は、**すべて broker に集約**し、ランチャーは `SSH_CONNECTION` 時にそれだけを呼ぶ。

| コマンド類 | 仲介の要否 | 理由 |
| --- | --- | --- |
| `list-sessions` | 済（実装あり） | ACL 迂回 |
| `attach --create-background` / create | 済（実装あり） | 同上 |
| `action *`（health 用 query） | **未（推奨）** | `Test-ZellijSessionResponsive` の SSH 対称化 |
| `kill-session` / `delete-session` | **未（推奨）** | `Remove-OneManagedSession` の SSH 対称化 |
| foreground `attach` | クライアントで実行（現状どおり） | TUI は SSH 端末上で表示するのが自然 |

**検証との接続**: Phase C でデスクトップから `action query-tab-names` は成功。SSH では同一コマンドが **失敗しうる**（DP-SSH-HEALTHCHECK）ため、broker へ `action` プロキシを足す価値が高い。

### E-2 health と attach の一貫性

| 方針 | メリット | デメリット |
| --- | --- | --- |
| A: SSH でも broker 経由で `action` | health と list が同じ信頼境界 | broker プロトコル拡張が必要 |
| B: SSH では health をスキップまたは緩和 | 変更が小さい | 半死セッションへの attach が再発しうる（PC と判定差） |

**提唱**: まず **A を目標**、移行期間は B の暫定（フラグまたは `SSH_CONNECTION` 専用パス）を明示し、受入テストで差分を測る。

### E-3 引継ぎ「技術的事実」との整合

| 事実 | 設計への反映 |
| --- | --- |
| `Start-Process -NoNewWindow` が ConPTY を保持しない | PC では probe + `& attach` の二段構え（現実装） |
| action と attach の応答性が一致しない場合がある | health 合格でも watchdog 必須（SSH は probe 制約により **別の検知**が要る） |

**※ 2026-03-26 突合**: 並行エージェントの PC 実測により、**probe の「健全なら即終了」前提は再現しない**ケースが報告された。最終方針は **Phase G**（probe 廃止・health 緩和）を正とする。

---

## Phase F — 他ドキュメント突合と最終コード修正計画（案）

### 参照した並行 doc_mart

| ファイル | 内容の要約 |
| --- | --- |
| `20260325__zellij_launcher_attach_hang_recovery_handoff.md` | attach ハング、create-verify mismatch、action vs attach の非対称、emergency reset 導線 |
| `20260325__broker_resilience_heartbeat_fallback_removal.md` | broker 不在時の SSH 直接作成が Named Pipe ACL 破壊の原因 → fallback 廃止、heartbeat、自動起動 |

### 矛盾・統合方針

- **一貫目的**: 共有セッションの「正」は **デスクトップ権限で作られた zellij IPC**。SSH は **broker 経由の操作**に寄せる。
- **未解決の継ぎ目**: 現在は **list/create は broker**、**health/delete は直 zellij** で、SSH で非対称。受入シナリオ（スマホから削除・健全性）を満たすには **broker 拡張が論理的に必要**。

### 修正計画（最小差分の候補順）

1. **`Start-ZellijBroker.ps1`**
   - プロトコル拡張: `action <session> <action-args...>` または `action` 1 行にエスケープ済みペイロード。
   - 応答: `OK:action:<stdout>` / `ERROR:...`（サイズ上限・タイムアウト明記）。
2. **`Enter-ZellijSession.ps1`**
   - `Test-ZellijSessionResponsive`: `SSH_CONNECTION` 時は `Request-BrokerAction`（新規）を呼ぶ。失敗時の扱い（attach 中止 vs 警告のみ）は **DP** でユーザー合意。
   - `Invoke-ZellijControlCommand`: SSH 時は broker 経由で同コマンドを実行（delete/kill）。
   - README: broker プロトコル版上げ・互換メモ。
3. **受入テスト**
   - ユーザー提示の **PC メイン / スマホ メイン** の両方で、D1〜D3 をチェックリスト化して記録。

### スコープ外（明示）

- Tailscale / OpenSSH ハードニング本体
- zellij 本体の Windows IPC バグ修正（上流 issue へ分離）

---

## Phase G — 並行エージェント突合（2026-03-26）と最終コード修正計画

### 参照した並行 doc_mart（本ラウンド）

| ファイル | エージェント |
| --- | --- |
| `20260325__zellij_shared_session_analysis__ClaudeCode.md` | ClaudeCode |
| `20260326__zellij_shared_session_analysis__Codex.md` | Codex |
| （本ファイル Phase A〜F） | CursorComposer |

### 合意した論点（3 文書の共通・補強）

| 論点 | 合意内容 |
| --- | --- |
| broker スコープ | `list` / `create` 以外に、**少なくとも `delete`（kill+delete の仲介）** を broker 化し、SSH からの対称性を取る（Codex E-2 / ClaudeCode H3 / 本 Phase F）。 |
| `action` / health | SSH では `Invoke-ZellijWithTimeout` 直叩きは ACL リスク。**broker 経由の `action` プロキシ**が望ましい。 |
| 単一 req/res ファイル | **競合リスク**あり（ClaudeCode S5 / Codex DP-FILE-IPC）。**request-id 付きファイル**またはキュー化が望ましい。最小変更は「ドキュメントで同時操作の制約を明記」（ClaudeCode H6 方針 C）。 |
| Profile / エントリ | `SSH_CONNECTION` と WT `-File` の違いは ClaudeCode S2 が補足（本ファイルはコード中心だった）。 |

### 衝突した実測・解釈（要扱い注意）

| 項目 | CursorComposer（Phase C） | 他エージェント |
| --- | --- | --- |
| `action query-tab-names`（デスクトップ） | **即時成功**（`Tab #1`） | Codex: **8s タイムアウト** / ClaudeCode: **長時間スタックしたプロセス**の指摘 |
| `Start-Process -NoNewWindow attach` probe | **健全なら即終了**（半死ならハング）という前提 | ClaudeCode DT-5b/c: **健全でもハング**（TUI 描画）。Codex C-5: **3 秒で終了しない** |

**結論（統合）**: 実測は **runtime 状態・同時プロセス・計測条件**に依存する。次を確定させる:

1. **probe 方式は「健全/半死の判別」に使えない**（ClaudeCode・Codexの実測が、本ファイルの Phase E-3 の前提と矛盾）。**本番 attach 前の probe 段階は廃止**し、直接 `& zellij attach`（SSH は既存どおり）に寄せるのが妥当。
2. **attach 前 health check を常時ゲートにしない**選択肢が有効（Codex E-3）。残す場合は **タイムアウト付き・警告のみ**、または **broker 経由の診断**に格下げ。
3. **zellij 0.44.0 Windows での `delete-session` / `kill-session` の挙動**は Codex と ClaudeCode で差異あり（active / not found 等）。**broker 経由で desktop 権限の同一パスを呼ぶ**実装後に再検証。

### 最終コード修正計画（優先度順）

実装は **ブランチ**上で行い、コミット単位を小さくする。以下は **計画**であり、実装完了の宣言は人間側。

#### P0 — 共有要件の核（SSH 対称）

1. **`Start-ZellijBroker.ps1`**
   - リクエスト種別: `delete <name>`（内部で `kill-session` + `delete-session --force` 相当を `Invoke-BrokerZellijCommand` 経由で実行。失敗時は `ERROR:`）。
   - オプション同時: `action <session> <arg...>`（stdout を返す。長さ上限・タイムアウト）。
2. **`Enter-ZellijSession.ps1`**
   - `Remove-OneManagedSession`: `$env:SSH_CONNECTION` 時は **broker `delete`** を呼ぶ。PC 直叩きは現状維持 or 統一も可（DP）。
   - `Test-ZellijSessionResponsive`: SSH 時は **`Request-BrokerAction`**（新規）を呼ぶ。PC 側は現状の `Invoke-ZellijWithTimeout` か、broker に統一（DP）。
3. **`README.md`**
   - broker プロトコル版上げ・同時リクエストの制約（または request-id 導入後の説明）。

#### P1 — 誤検知・ハングの削減

4. **`Invoke-ZellijAttachWithWatchdog`**
   - **probe フェーズ（`Start-Process -NoNewWindow`）を削除**。`Attach-ZellijSession` に続く **health の扱い**（P0 後の `Test-ZellijSessionResponsive`）と整合させる。
5. **`Test-ZellijSessionResponsive`**
   - 常時 attach ブロックを **緩め**る: タイムアウト時は **警告のみで attach 継続**、または **環境変数で health 無効化**（Codex 提唱と整合）。**DP** でユーザー承認。

#### P2 — 信頼性・保守性

6. **broker IPC**: request-id 付きファイル（`request.<id>.txt` → `response.<id>.txt`）または単一ロック。**最小**は README に「複数 SSH から同時に broker 操作しない」。

#### P3 — 機能削減（任意・別コミット）

7. ClaudeCode S7 の表（bootstrap / foreign import 簡略化 / CIM 経路B 等）を **別 DP** で検討。受入シナリオを満たす範囲でのみ削る。

### スマホ実機で埋める検証（未完了）

Codex「Pending smartphone verification」および ClaudeCode DS-1〜DS-6 に相当。**P0 実装後**に実施する。

### 変更対象ファイル（予定）

| ファイル | 変更内容 |
| --- | --- |
| `Start-ZellijBroker.ps1` | `delete` / `action`、プロトコル拡張、optional request-id |
| `Enter-ZellijSession.ps1` | SSH 削除・SSH health の broker 化、watchdog probe 削除、health 緩和 |
| `README.md` | プロトコル・制約・トラブルシュート |
| `Install-ZellijSharedSession.ps1` | 必要なら broker タスク説明の追記のみ |

---

## ChangeLog

| 日付 | 変更 |
| --- | --- |
| 2026-03-25 | 初版: Phase A〜F を同一ファイルに統合（CursorComposer） |
| 2026-03-25 | 並行エージェント待ちゲートを追記。`parallel_gate: awaiting_other_agents`、再開チェックリストを固定 |
| 2026-03-26 | Phase G: ClaudeCode / Codex 突合、probe 廃止・health 緩和・broker delete/action を含む最終修正計画に更新。`parallel_gate: merged_20260326` |

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| Phase C — 動的テスト（PC 限定・自動化できた範囲） | （未還元） | 後続の `20260326__zellij_req_code_map__CursorComposer.md` に包含 |
| Phase E — 理想実装・設計の提唱（仮説と検証の接続） | （未還元） | 後続の統合文書に包含 |
| Phase G — 並行エージェント突合（2026-03-26）と最終コード修正計画 | （未還元） | 後続の統合文書に包含 |
