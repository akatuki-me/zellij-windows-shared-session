<!-- 統合台帳（このファイル内がコミュニケーション面）
- B: PC⇔スマホ共有ターミナルセッションシステムのコードベースに対し、受入シナリオからの体系的トレーサビリティが不在
- M: 3 エージェント並行調査の統合 + 独自コード読解により、修正計画の基礎となる構造化現状把握を固定する
- W: 静的解析 + PC 限定動的テスト。SSH/スマホ側テストは PHONE-xx としてスコープアウト
- P: 受入シナリオ→関数→責務→クリティカルパス→ギャップ→動的観察要件の 5 層トレーサビリティドキュメント
- Means: Enter-ZellijSession.ps1 (1845行) + Start-ZellijBroker.ps1 (290行) + 補助スクリプトの全関数を対象とする静的解析
- Constraints: コードの変更は行わない。行番号はコミット 8edee05 時点
- NonGoals: コード修正提案、リファクタリング実施
- Unknown: SSH named pipe ACL の実挙動（G6/PHONE-02）、broker create→SSH attach のタイミング窓（PHONE-04）、ZELLIJ_SOCKET_DIR SSH 側設定状態（PHONE-01）
- DP: DP-DOC-DEPTH 状態(決定) テキストベースコールチェーン採用 / DP-DOC-LANG 状態(決定) 本文日本語+技術用語英語 / DP-PIPE-DACL 状態(未決) PHONE-02で判定 / DP-FORCE-CLOSE 状態(未決) PHONE-03で判定 / DP-CREATE-TTL 状態(未決) PHONE-04で判定
- H: なし
- ChangeLog:
  - 2026-03-26 初版作成（5 層トレーサビリティ静的解析、3 エージェント統合 + 独自発見）
  - 2026-03-26 Peer review 追記（Cursor Composer、Codex / CursorComposer 稿との突合）
  - 2026-03-26 返答追記（Cursor Composer: Peer review・Codex Review Note への回答・対応方針）
  - 2026-03-26 §12.5 更新・§12.7・§13・末尾 Codex 再返答（クローズ/オープン整理）
  - 2026-03-26 §13.1 ローカル検証・§14 ユーザー向け CQ（Cursor Composer）。最終返答追記（CursorComposer 稿）
  - 2026-03-26 §14 ユーザー決定追記（broker 廃止予定・README 文面・state 移行・U-G14 該当外）。正本は CursorComposer 稿
  - 2026-03-26 §13.0/13.2 更新（PHONE 結果・U-SERIAL）、Codex open 陳腐化、末尾 Cursor Composer 最終整理
  - 2026-03-26 §13.2 U-SERIAL 要件固定（同じセッション復帰必須・session_serialization 方針）。正本は CursorComposer 稿
  - 2026-03-26 Codex thread closure open 陳腐化・Cursor Composer 事後整理（PHONE 後）、G12 grep 再確認
-->

| 種別 | 値 |
|---|---|
| type | session |
| agent | ClaudeCode |
| op_id | op_20260326__zellij_req_func_trace_claudecode |
| base_commit | 8edee05 (fix/attach-timeout-watchdog) |
| purpose | 受入シナリオから関数・責務・クリティカルパス・ギャップまでの 5 層トレーサビリティを固定する静的解析記録 |
| parallel_gate | static_analysis_only |
| final_state | static_map_ready |
| ref | 20260325 ClaudeCode分析, 20260325 CursorComposer分析, 20260326 Codex分析, 20260326 iridescent_axis最終レビュー |

---

# Zellij 共有セッション：要件→関数→責務→クリティカルパス・ギャップ解析

## 1. 要件モデル（L0-L2）

### 1.1 L0: 核心要件

> PC のターミナルをスマホからも使用する。

### 1.2 L1: 能力要件

核心要件を実現するために必要な 5 つの能力。各能力は PC（直接）と SSH（スマホ経由）の両方で動作する必要がある。

| ID | 能力 | PC 経路 | SSH 経路 |
|---|---|---|---|
| CAP-LIST | セッション一覧取得 | direct `zellij list-sessions` | broker `list` |
| CAP-CREATE | セッション作成 | direct `zellij attach --create-background` | broker `create` |
| CAP-ATTACH | セッション接続 | direct `& zellij attach` (foreground) | 同（SSH PTY 経由） |
| CAP-DELETE | セッション削除 | direct `kill-session` + `delete-session --force` | broker `delete` |
| CAP-BYPASS | ランチャーをスキップして通常シェルへ | `$script:launcherDone = $true` | 同 |

**PC/SSH 分岐の根拠**: SSH ログオンセッションでは Windows named pipe ACL により zellij IPC にアクセスできない（仮。G6 で検証が必要）。broker がデスクトップ権限で仲介することでこれを回避する。

### 1.3 L2: 受入シナリオ

#### PC メインテスト

| Step | 操作者 | 操作 | 期待結果 |
|---|---|---|---|
| P1 | PC | ターミナル起動、Enter | 既定セッション `main` が開く |
| P2 | PC | テスト用に入力 | セッション内にテキストが表示される |
| S1 | スマホ | ターミナル起動、Enter | 同じ `main` セッションに接続。PC の入力が見える |
| P3 | PC | 新しいセッション作成 [n] | 新セッションが作成され接続される |
| P4 | PC | テスト用に入力 | 新セッション内にテキストが表示される |
| S2 | スマホ | 作成したセッションに入る [e] | 新セッションへの接続を確認 |
| P5 | PC | 既存セッションから新セッションに切替 [e] | 選択したセッションに接続 |
| S3 | スマホ | 既存セッションから新セッションに切替 [e] | 選択したセッションに接続 |
| P6 | PC | 作成したセッションを削除 [d] | セッションが削除される |
| S4 | スマホ | 既存セッションのリストから消失を確認 [e] | 削除されたセッションが一覧に表示されない |
| P7 | PC | [b] で通常シェルを開く | ランチャーを抜けて通常 PowerShell へ |
| S5 | スマホ | [b] で通常シェルを開く | ランチャーを抜けて通常シェルへ |

#### スマホ メインテスト

上記 PC メインテストの PC/スマホを完全に入れ替える。
**差分ポイント**: スマホ（SSH）からの create/delete は broker 経由になるため、CAP-CREATE/CAP-DELETE の SSH 経路が使用される。

---

## 2. Layer 1 — 受入シナリオ → 関数マッピング

### 2.1 PC メインテスト マッピング

| Step | メニュー | 環境 | 主関数チェーン | broker | state 変更 |
|---|---|---|---|---|---|
| P1 | `[Enter]` | PC | `Open-DefaultSession` → `Get-RuntimeSessionNames`(direct) → [存在] `Attach-ZellijSession` / [不在] `Start-ManagedCreateAndAttach` | No | Add (初回のみ) |
| P2 | — | PC | (zellij 内操作。ランチャー関与なし) | — | — |
| S1 | `[Enter]` | SSH | `Open-DefaultSession` → `Get-RuntimeSessionNames`(`Request-BrokerListSessions`) → `Attach-ZellijSession` | list | None |
| P3 | `[n]` | PC | `New-SessionName` → `Start-ManagedCreateAndAttach` → `Start-ZellijRuntimeCreate`(direct) → `Wait-ForRuntimeSessionVisibility` → `Add-ManagedSessionRecord` → `Attach-ZellijSession` | No | Add |
| P4 | — | PC | (zellij 内操作) | — | — |
| S2 | `[e]` | SSH | `Select-ExistingSession` → `Get-SessionInventory`(`Get-RuntimeSessionNames` via broker) → managed-present 選択 → `Attach-ZellijSession` | list | None |
| P5 | `[e]` | PC | `Select-ExistingSession` → `Get-SessionInventory`(direct) → 選択 → `Attach-ZellijSession` | No | None |
| S3 | `[e]` | SSH | 同 S2 | list | None |
| P6 | `[d]` | PC | `Remove-ZellijSessions` → `Get-SessionInventory`(direct) → `Remove-OneManagedSession`(direct: `Invoke-ZellijControlCommand`×2 → verify → `Remove-ManagedSessionRecord`) | No | Remove |
| S4 | `[e]` | SSH | `Select-ExistingSession` → `Get-SessionInventory`(broker list) → 一覧に対象なし | list | None |
| P7 | `[b]` | PC | `$script:launcherDone = $true` | No | None |
| S5 | `[b]` | SSH | 同 P7 | No | None |

### 2.2 スマホ メインテスト 差分

PC メインテストと経路が異なるステップのみ記載。

| Step | 差分 |
|---|---|
| P1(スマホ起動) | SSH 経由: `Get-RuntimeSessionNames` → `Request-BrokerListSessions` |
| P1(スマホ create) | SSH: `Start-ZellijRuntimeCreate` → `Request-BrokerCreateSession` → broker `Invoke-BrokerCreate` |
| P3(スマホ create) | 同上 |
| P6(スマホ delete) | SSH: `Remove-OneManagedSession` → `Request-BrokerDeleteSession` → broker `Invoke-BrokerDelete` |

### 2.3 PC/SSH 分岐判定

分岐は `$env:SSH_CONNECTION` の有無で決定される（`Get-RuntimeSessionNames` L164, `Start-ZellijRuntimeCreate` L1011, `Remove-OneManagedSession` L1455）。

---

## 3. Layer 2 — 全関数 責務分類表

### 3.1 分類定義

| カテゴリ | 定義 | 受入シナリオとの関係 |
|---|---|---|
| **CORE** | 受入シナリオのクリティカルパス上にある | 直接通る |
| **SUPPORT** | CORE が依存する基盤機能（state/lock/IPC/parse/utility） | 間接的に通る |
| **RECOVERY** | 正常フロー外の障害回復（emergency reset/repair） | 障害時のみ |
| **PERIPHERAL** | 日常の受入シナリオで通らない（bootstrap/dead code/foreign/migration） | 通らない |

### 3.2 Enter-ZellijSession.ps1 関数分類表（41 関数）

| # | 関数名 | 行範囲 | 行数 | カテゴリ | 根拠 | 主な呼び出し元 |
|---|---|---|---|---|---|---|
| 1 | `Test-ConfirmationInput` | 57-68 | 12 | SUPPORT | UI 確認正規化 | `Remove-OneManagedSession`, `Invoke-ZellijEmergencyReset` |
| 2 | `Get-RuntimeStatusLabel` | 72-85 | 14 | SUPPORT | ステータスコード→日本語ラベル | `Repair-ZellijZombies` |
| 3 | `Split-ZellijLines` | 89-104 | 16 | SUPPORT | 出力パーサ | `Get-RuntimeSessionNames` |
| 4 | `Invoke-ZellijWithTimeout` | 108-141 | 34 | SUPPORT | タイムアウト付き zellij CLI ラッパー | `Get-RuntimeSessionNames`, `Start-ZellijRuntimeCreate`, `Invoke-ZellijControlCommand` 他 |
| 5 | `Get-RuntimeSessionNames` | 146-213 | 68 | **CORE** | セッション一覧取得（CAP-LIST） | `Open-DefaultSession`, `Get-SessionInventory`, `Wait-ForRuntimeSessionVisibility` 他 |
| 6 | `New-LauncherState` | 217-223 | 7 | SUPPORT | state オブジェクトファクトリ | `Add-ManagedSessionRecord`, `Start-LauncherStateBootstrap` |
| 7 | `Read-LauncherState` | 227-285 | 59 | SUPPORT | state ファイル読取+バリデーション | `Open-DefaultSession`, `Get-SessionInventory`, `Add/Remove-ManagedSessionRecord` |
| 8 | `Write-LauncherStateAtomic` | 291-306 | 16 | SUPPORT | アトミック state 永続化（temp+move） | `Add/Remove-ManagedSessionRecord`, `Start-LauncherStateBootstrap` |
| 9 | `Open-LauncherStateLock` | 310-334 | 25 | SUPPORT | 排他ファイルロック取得 | `Invoke-WithLauncherStateLock` |
| 10 | `Invoke-WithLauncherStateLock` | 338-362 | 25 | SUPPORT | ロック付き ScriptBlock 実行 | `Add/Remove-ManagedSessionRecord`, `Start-LauncherStateBootstrap` |
| 11 | `Get-ManagedSessionRecord` | 366-375 | 10 | SUPPORT | state 内セッション検索 | `Open-DefaultSession`, `New-SessionName`, `Add-ManagedSessionRecord` |
| 12 | `Add-ManagedSessionRecord` | 379-418 | 40 | SUPPORT | state にセッション追加/更新 | `Start-ManagedCreateAndAttach`, `Import-ForeignSessionAndAttach` |
| 13 | `Remove-ManagedSessionRecord` | 422-450 | 29 | SUPPORT | state からセッション削除 | `Remove-OneManagedSession`, `Resolve-ManagedMissingSession` |
| 14 | `Resolve-MultiSessionSelection` | 454-489 | 36 | PERIPHERAL | Bootstrap 専用の複数選択パーサ（"1,3,all"） | `Start-LauncherStateBootstrap` のみ |
| 15 | `Start-LauncherStateBootstrap` | 493-570 | 78 | PERIPHERAL | 初回起動時の既存セッション移行 | Main block L1795 |
| 16 | `Get-ZellijSessionNames` | 572-583 | 12 | PERIPHERAL | **Dead code**: 定義のみ、呼出ゼロ | なし |
| 17 | `Test-ZellijSessionExists` | 585-596 | 12 | SUPPORT | セッション存在チェック | (内部参照用だが現時点で直接の呼出元を確認できず — 要注意) |
| 18 | `Test-BrokerAlive` | 598-622 | 25 | SUPPORT | broker 生存確認（PID+heartbeat） | `Ensure-BrokerRunning`, Main block L1799, `Invoke-ZellijEmergencyReset` |
| 19 | `Ensure-BrokerRunning` | 627-652 | 26 | SUPPORT | broker 自動起動（Task Scheduler 経由） | `Send-BrokerRequest`, Main block L1801 |
| 20 | `Send-BrokerRequest` | 656-701 | 46 | **CORE** | broker IPC トランスポート（ファイルベース req/res） | `Request-BrokerListSessions`, `Request-BrokerCreateSession`, `Request-BrokerDeleteSession` |
| 21 | `Request-BrokerListSessions` | 705-744 | 40 | **CORE** | SSH セッション一覧（broker list） | `Get-RuntimeSessionNames` (SSH path) |
| 22 | `Request-BrokerCreateSession` | 746-772 | 27 | **CORE** | SSH セッション作成（broker create） | `Start-ZellijRuntimeCreate` (SSH path) |
| 23 | `Request-BrokerDeleteSession` | 777-800 | 24 | **CORE** | SSH セッション削除（broker delete） | `Remove-OneManagedSession` (SSH path) |
| 24 | `Test-ZellijSessionResponsive` | 805-837 | 33 | PERIPHERAL | **Dead code**: 定義のみ、呼出ゼロ。probe 方式廃止の残骸 | なし |
| 25 | `Invoke-ZellijAttachWithWatchdog` | 843-855 | 13 | **CORE** | foreground attach 実行（名前が実態と不一致: watchdog なし） | `Attach-ZellijSession` |
| 26 | `Attach-ZellijSession` | 860-873 | 14 | **CORE** | attach エントリポイント（CAP-ATTACH） | `Open-DefaultSession`, `Start-ManagedCreateAndAttach`, `Select-ExistingSession` 他 |
| 27 | `Wait-ForRuntimeSessionVisibility` | 877-924 | 48 | SUPPORT | create 後のランタイム可視性ポーリング | `Start-ManagedCreateAndAttach`, `Restore-ManagedSessionAndAttach` |
| 28 | `Invoke-ZellijEmergencyReset` | 928-994 | 67 | RECOVERY | 全 zellij プロセス kill + メタデータクリア | `Start-ManagedCreateAndAttach`, `Restore-ManagedSessionAndAttach` |
| 29 | `Start-ZellijRuntimeCreate` | 998-1038 | 41 | **CORE** | セッション作成（PC direct / SSH broker）（CAP-CREATE） | `Start-ManagedCreateAndAttach`, `Restore-ManagedSessionAndAttach` |
| 30 | `Start-ManagedCreateAndAttach` | 1042-1097 | 56 | **CORE** | create → verify → state → attach オーケストレータ | Main loop [n], `Open-DefaultSession`(create path) |
| 31 | `Open-DefaultSession` | 1101-1135 | 35 | **CORE** | 既定セッション開始（[Enter]） | Main loop [Enter] |
| 32 | `Get-SessionInventory` | 1139-1177 | 39 | SUPPORT | state × runtime クロスリファレンス | `Select-ExistingSession`, `Remove-ZellijSessions`, `Repair-ZellijZombies` |
| 33 | `Invoke-ZellijControlCommand` | 1181-1213 | 33 | **CORE** | 非対話 zellij コマンド実行（kill/delete） | `Remove-OneManagedSession` (PC path) |
| 34 | `Restore-ManagedSessionAndAttach` | 1217-1264 | 48 | RECOVERY | managed-missing セッション再作成 | `Resolve-ManagedMissingSession` |
| 35 | `Import-ForeignSessionAndAttach` | 1268-1285 | 18 | PERIPHERAL | 外部セッション取り込み | `Select-ExistingSession` (foreign path) |
| 36 | `Resolve-ManagedMissingSession` | 1289-1323 | 35 | PERIPHERAL | managed-missing サブメニュー | `Select-ExistingSession` (missing path) |
| 37 | `Select-ExistingSession` | 1327-1416 | 90 | **CORE** | 既存セッション選択（[e] メニュー） | Main loop [e] |
| 38 | `Remove-OneManagedSession` | 1420-1482 | 63 | **CORE** | 単一セッション削除（PC direct / SSH broker）（CAP-DELETE） | `Remove-ZellijSessions` |
| 39 | `Remove-ZellijSessions` | 1486-1553 | 68 | **CORE** | 削除 UI（[d] メニュー） | Main loop [d] |
| 40 | `New-SessionName` | 1555-1588 | 34 | **CORE** | セッション名入力+バリデーション | Main loop [n] |
| 41 | `Repair-ZellijZombies` | 1590-1783 | 194 | RECOVERY | zombie/orphan 診断・停止 | Main loop [r] |

### 3.3 Start-ZellijBroker.ps1 関数分類表（4 関数）

| # | 関数名 | 行範囲 | 行数 | カテゴリ | 根拠 |
|---|---|---|---|---|---|
| 42 | `Invoke-BrokerZellijCommand` | 90-122 | 33 | SUPPORT | タイムアウト付き zellij CLI ラッパー（broker 側） |
| 43 | `Invoke-BrokerList` | 127-141 | 15 | **CORE** | デスクトップ権限での list-sessions |
| 44 | `Invoke-BrokerCreate` | 144-177 | 34 | **CORE** | デスクトップ権限でのセッション作成 |
| 45 | `Invoke-BrokerDelete` | 181-223 | 43 | **CORE** | デスクトップ権限でのセッション削除（kill+delete+verify） |

### 3.4 補助スクリプト関数分類表

| ファイル | 関数名 | カテゴリ | 根拠 |
|---|---|---|---|
| Install-ZellijSharedSession.ps1 | `Normalize-LineEndings` (L10) | SUPPORT | インストーラ専用 |
| Install-ZellijSharedSession.ps1 | `Convert-ToWindowsLineEndings` (L19) | SUPPORT | インストーラ専用 |
| Install-ZellijSharedSession.ps1 | `Write-Utf8NoBomFile` (L28) | SUPPORT | インストーラ専用 |
| Install-ZellijSharedSession.ps1 | `Set-ManagedBlock` (L45) | SUPPORT | Profile.ps1 冪等ブロック管理 |
| Install-ZellijSharedSession.ps1 | `Test-ShouldAutoEnterZellij` (L121, L158) | SUPPORT | ランチャー自動起動判定（Profile 埋込） |
| Install-ZellijSharedSession.ps1 | `global:zj` (L133, L170) | SUPPORT | ランチャー手動起動用エイリアス（Profile 埋込） |
| Register-ZellijBrokerTask.ps1 | (手続き型、関数なし) | SUPPORT | Task Scheduler 登録 |

### 3.5 分類サマリ

| カテゴリ | 関数数 | 行数概算 | 全体比率 |
|---|---|---|---|
| **CORE** | 19 | ~740 | 35% |
| **SUPPORT** | 18 | ~590 | 28% |
| **RECOVERY** | 3 | ~310 | 15% |
| **PERIPHERAL** | 5 | ~180 | 8% |
| Main block + guards + config | — | ~290 | 14% |
| **合計** | 45 | ~2110 | 100% |

**所見**: CORE + SUPPORT で 63% を占める。RECOVERY (15%) は emergency reset と repair で大部分を消費。PERIPHERAL (8%, ~180 行) は削除候補だが受入シナリオに影響しない。

---

## 4. Layer 3 — クリティカルパス解析

### 4.1 シナリオ P1+S1: 既定セッション open + 同一セッション確認

#### PC 側（P1: 既定セッションを開く）

```
MainLoop [Enter] (L1820-1822)
└→ Open-DefaultSession("main") (L1101)
   ├→ Get-RuntimeSessionNames() (L146)
   │  └→ [PC] Invoke-ZellijWithTimeout("list-sessions","--short","--no-formatting") (L108)
   │     └→ zellij.exe list-sessions --short --no-formatting [timeout: 5s]
   ├→ Read-LauncherState() (L227)
   │
   ├─ [セッション存在 + state に記録あり] ─→ Attach-ZellijSession("main") (L860)
   │  └→ Invoke-ZellijAttachWithWatchdog("main") (L843)
   │     └→ & zellij.exe attach main [foreground, ブロッキング]
   │
   └─ [セッション不在] ─→ Start-ManagedCreateAndAttach("main") (L1042)
      ├→ Start-ZellijRuntimeCreate("main") (L998)
      │  └→ [PC] Invoke-ZellijWithTimeout("attach","--create-background","main") [timeout: 10s]
      ├→ Wait-ForRuntimeSessionVisibility("main") (L877)
      │  └→ Get-RuntimeSessionNames() ×4 (即時 + 3×500ms)
      ├→ Add-ManagedSessionRecord("main","created","local") (L379)
      │  └→ Invoke-WithLauncherStateLock → Read → modify → Write-LauncherStateAtomic
      └→ Attach-ZellijSession("main") (L860)
```

**State 遷移**:

| タイミング | launcher_state.json |
|---|---|
| 操作前（初回） | ファイル不在 or sessions: [] |
| 操作後 | sessions: [{name:"main", origin:"created", created_via:"local"}] |

#### SSH 側（S1: 同じセッションに接続）

```
MainLoop [Enter] (L1820-1822)
└→ Open-DefaultSession("main") (L1101)
   ├→ Get-RuntimeSessionNames() (L146)
   │  └→ [SSH] Request-BrokerListSessions() (L705)
   │     └→ Send-BrokerRequest("list") (L656)
   │        ├→ Ensure-BrokerRunning() (L627)
   │        │  └→ Test-BrokerAlive() → [dead] Start-ScheduledTask / [alive] skip
   │        ├→ Write "list" → create-request.txt
   │        └→ Poll create-response.txt (200ms × max 50 = 10s)
   │           └→ Broker: Invoke-BrokerList() → "OK:list:main"
   │
   └→ [セッション "main" 存在] → Attach-ZellijSession("main") (L860)
      └→ & zellij.exe attach main [foreground over SSH PTY]
```

**State 遷移**: なし（attach のみ）

**障害ポイント**:

| ポイント | 影響 | 現在の緩和策 |
|---|---|---|
| `list-sessions` timeout (5s) | セッション一覧不明 → degraded mode | managed record があれば直接 attach 試行 |
| broker 不在 (SSH 側) | list 不可 → セッション選択不能 | `Ensure-BrokerRunning` で Task Scheduler 経由自動起動 |
| `attach` hang | TUI 描画されずブロック | ユーザー Ctrl+C → メニューに戻る |

### 4.2 シナリオ P3+S2: 新規セッション create + 相手端末 attach

#### PC 側（P3: 新しいセッション作成 [n]）

```
MainLoop [n] (L1828-1831)
├→ New-SessionName() (L1555)
│  ├→ Read-Host "セッション名"
│  ├→ Validate: ^[A-Za-z0-9._-]+$
│  ├→ Get-RuntimeSessionNames() → 名前重複チェック
│  └→ Read-LauncherState() → Get-ManagedSessionRecord() → state 重複チェック
│
└→ Start-ManagedCreateAndAttach(name) (L1042)
   ├→ Start-ZellijRuntimeCreate(name) (L998)
   │  └→ [PC] Invoke-ZellijWithTimeout("attach","--create-background",name) [timeout: 10s]
   ├→ Wait-ForRuntimeSessionVisibility(name) (L877)
   │  └→ 4 回ポーリング (0ms + 3×500ms)
   │     └→ [visible] → 続行
   │     └→ [mismatch/timeout] → Invoke-ZellijEmergencyReset() → retry 1 回
   ├→ Add-ManagedSessionRecord(name,"created","local") (L379)
   └→ Attach-ZellijSession(name) (L860)
```

#### SSH 側（S2: 作成されたセッションに入る [e]）

```
MainLoop [e] (L1824-1826)
└→ Select-ExistingSession() (L1327)
   ├→ Get-SessionInventory() (L1139)
   │  ├→ Read-LauncherState() → sessions 配列
   │  └→ Get-RuntimeSessionNames() → [SSH] broker list
   │     → ManagedPresent / ManagedMissing / ManagedUnknown / Foreign に分類
   │
   ├→ [一覧表示: 番号付き]
   │  └→ managed-present: "[管理] name"
   │
   ├→ Read-Host "番号選択"
   │
   └→ [managed-present 選択] → Attach-ZellijSession(name) (L860)
```

**State 遷移**:

| タイミング | launcher_state.json |
|---|---|
| P3 操作前 | sessions: [{name:"main",...}] |
| P3 操作後 | sessions: [{name:"main",...}, {name:"<new>", origin:"created", created_via:"local"}] |
| S2 操作後 | 変更なし |

### 4.3 シナリオ P5+S3: セッション切替（[e] メニュー）

PC/SSH とも `Select-ExistingSession` → `Get-SessionInventory` → 選択 → `Attach-ZellijSession` の同一パス。
L1327-1416 のループ内で `Get-SessionInventory` が毎回呼ばれる（キャッシュなし — 最新状態を反映するための設計判断だが I/O コスト）。

**差分**: PC は direct `list-sessions`、SSH は broker `list`。

### 4.4 シナリオ P6+S4: セッション削除 + 一覧消失確認

#### PC 側（P6: セッション削除 [d]）

```
MainLoop [d] (L1833-1834)
└→ Remove-ZellijSessions() (L1486)
   ├→ Get-SessionInventory() (L1139) → managed-present/missing 分類
   ├→ [一覧表示: managed のみ]
   ├→ Read-Host "番号選択"
   └→ Remove-OneManagedSession(name, "present") (L1420)
      │
      ├─ [PC path, L1460-1463] ──────────────────
      │  ├→ Invoke-ZellijControlCommand("kill-session",name) (L1181)
      │  │  └→ Invoke-ZellijWithTimeout [timeout: 10s]
      │  └→ Invoke-ZellijControlCommand("delete-session",name,"--force") (L1181)
      │     └→ Invoke-ZellijWithTimeout [timeout: 10s]
      │
      ├→ Get-RuntimeSessionNames() → verify: name が一覧にないこと
      │  └→ [まだ存在] → Warning "削除できませんでした"、state 変更しない
      │  └→ [消失確認] → 続行
      │
      └→ Remove-ManagedSessionRecord(name) (L422)
         └→ Invoke-WithLauncherStateLock → Read → filter → Write-LauncherStateAtomic
```

#### SSH 側（P6 相当をスマホから実行する場合）

```
Remove-OneManagedSession(name, "present") (L1420)
   │
   ├─ [SSH path, L1455-1458] ──────────────────
   │  └→ Request-BrokerDeleteSession(name) (L777)
   │     └→ Send-BrokerRequest("delete name") (L656)
   │        └→ Broker: Invoke-BrokerDelete(name) (L181)
   │           ├→ kill-session name [timeout: 10s]
   │           ├→ delete-session name --force [timeout: 10s]
   │           └→ list-sessions → verify (broker 側) → "OK:delete:name"
   │
   ├→ Get-RuntimeSessionNames() → verify (launcher 側、二重確認)
   └→ Remove-ManagedSessionRecord(name) (L422)
```

**障害ポイント**:

| ポイント | 影響 | 現在の緩和策 |
|---|---|---|
| `kill-session` exit code 不安定 (G5) | kill が無視される可能性 | `delete-session --force` で後続カバー |
| `delete-session --force` exit 2 でセッション残存 (G5) | 削除失敗 | verify で検知 → state 変更しない（fail-closed） |
| broker delete timeout | SSH から削除不可 | launcher 側 10s timeout → ユーザーに通知 |

#### SSH 側（S4: 消失確認）

```
MainLoop [e] (L1824-1826)
└→ Select-ExistingSession() (L1327)
   └→ Get-SessionInventory() → broker list → 対象セッションが一覧にない → 表示されない
```

### 4.5 シナリオ P7+S5: bypass [b]

```
MainLoop [b] (L1839-1840)
└→ $script:launcherDone = $true
   → while ループ脱出 → 通常 PowerShell プロンプトへ
```

関数呼び出しなし。state 変更なし。broker 通信なし。

### 4.6 逆方向（スマホ主導）の差分まとめ

| 操作 | PC 主導時の経路 | スマホ主導時の差分 |
|---|---|---|
| create | direct `attach --create-background` | `Request-BrokerCreateSession` → broker `Invoke-BrokerCreate` |
| delete | direct `kill-session` + `delete-session --force` | `Request-BrokerDeleteSession` → broker `Invoke-BrokerDelete` |
| list | direct `list-sessions` | `Request-BrokerListSessions` → broker `Invoke-BrokerList` |
| attach | direct `& zellij attach` | 同（SSH PTY 経由、差異なし） |
| state 変更 | 同一 launcher_state.json を参照 | 同一（共有ディスク上の同一ファイル） |

**核心的な差異**: SSH からの操作は `Send-BrokerRequest` (L656) を経由するため、broker の可用性に依存する。broker 不在時は create/delete/list が不可。attach のみ直接実行可能（named pipe 経由で zellij に接続 — ただし G6 で ACL 検証が必要）。

---

## 5. Layer 4 — ギャップ解析

### 5.1 既知課題一覧表

| ID | 課題 | 発見元 | カテゴリ | 現状 |
|---|---|---|---|---|
| G1 | Probe method 廃止済み（L20 コメント残存、`Test-ZellijSessionResponsive` 定義残存） | ClaudeCode DT-5b/c, Codex C-5 | Dead code | 解消済み（実装削除済み、定義残存） |
| G2 | `Test-ZellijSessionResponsive` (L805-837): 定義のみ、呼出ゼロ | 全 3 エージェント | Dead code | 削除可。33 行 |
| G3 | `Invoke-ZellijAttachWithWatchdog` (L843-855): 名前が実態と不一致（watchdog ロジックなし） | CursorComposer 3.3 | 命名不整合 | リネーム候補: `Invoke-ZellijAttachForeground` |
| G4 | 単一ファイル IPC レース: `create-request.txt` / `create-response.txt` が 1 組のみ | ClaudeCode S5/H6, Codex DP-FILE-IPC | 設計制約 | 同時 SSH リクエストで request 上書き。日常は低確率 |
| G5 | `delete/kill` Windows zellij 0.44.0 で挙動不安定: `kill-session` 非存在 exit 1、`delete-session --force` 非存在 exit 2、ゾンビに対しては delete が "successfully deleted" exit 0 を返すがプロセス/メタデータ残存 | Codex C-4, ClaudeCode DT-7, **PC 動的テスト DT-PC-09b で確認** | 外部依存 | broker/launcher 両方で verify 実装済み（fail-closed） |
| G6 | SSH named pipe ACL: broker の必要性前提が未検証。`ZELLIJ_SOCKET_DIR` 統一で ACL 問題が解消される可能性 | ClaudeCode D-2 | **アーキテクチャ前提** | DYN-01 で実機検証が必要。確認結果次第で broker の必要性が変わる |
| G7 | PERIPHERAL コード ~180 行: Bootstrap(78行) + Foreign import(18行) + Managed-missing submenu(35行) + Dead code(45行) | ClaudeCode S7 | 削除候補 | 受入シナリオに影響しない。削除は安全だが優先度低 |
| G8 | Lock + read/modify/write パターン 3 箇所重複: `Add-ManagedSessionRecord`(L379), `Remove-ManagedSessionRecord`(L422), `Start-LauncherStateBootstrap`(L493) | コード観察 | DRY 違反 | `Invoke-WithLauncherStateLock` がラッパーだが、内部の read→modify→write が各所にコピー |
| G9 | `Get-ZellijSessionNames` (L572-583): 定義のみ、呼出ゼロ | コード観察 | Dead code | 12 行。`Get-RuntimeSessionNames` のラッパーだったが使われていない |
| G12 | `Test-ZellijSessionExists` (L585-596): 定義のみ、呼出ゼロ | コード観察+検証エージェント確認（本分析で新規発見） | Dead code | 12 行。`Get-RuntimeSessionNames` を呼んで名前一致を返すが、コードベース全体で参照なし |
| G10 | Session origin "migrated": `Start-LauncherStateBootstrap` (L551) でのみ設定。日常操作では "created" か "imported" のみ | コード観察 | 不使用分類値 | Bootstrap が PERIPHERAL のため影響なし |
| G11 | Broker ヘッダーコメント (L6-9) に `delete` コマンド未記載。実装 (L243,256) は対応済み | コード観察（本分析で新規発見） | ドキュメント不整合 | `delete <name>` の説明を追加すべき |
| G13 | **`ZELLIJ_SOCKET_DIR` 未設定でセッション不可視**: 環境変数なしでは `list-sessions` が全セッションを検出できない。SSH 側でこの変数が確実に設定される必要がある | **PC 動的テスト DT-PC-12 で発見** | **環境変数依存** | ランチャー L9 と broker L33 で設定済みだが、SSH Profile 設定漏れがあると全操作が失敗する |
| G14 | **Broker delete が非存在セッションに `OK:delete` を返す**: verify ロジックが「一覧に不在 = 削除成功」と判定するため、存在しないセッションの削除も成功扱い | **PC 動的テスト DT-PC-20 で発見** | 論理バグ | ランチャーは managed-present のみ削除するため実害は低いが、異常系での誤判定リスク |
| G15 | `launcher_state.json` のタイムスタンプ形式が混在: `"03/25/2026 13:19:35"`（ロケール依存）と `"2026-03-26T01:44:01Z"`（ISO8601）が共存 | **PC 動的テスト DT-PC-24 で発見** | データ品質 | `managed_at` フィールドの書式が実行環境のロケールに依存。パース時に問題となる可能性 |
| G16 | stale `.tmp` ファイル未クリーンアップ: `launcher_state.72b05191ad9e400a9b31b297c52e49a9.tmp` が残存 | **PC 動的テスト DT-PC-21 で発見** | リソースリーク | `Write-LauncherStateAtomic` のクラッシュ時 temp ファイルが残る。軽微だが長期運用で蓄積 |
| G17 | **IPC レース条件 PC 実証**: 連続書込みで last-write-wins 確認。先行リクエストは処理されない | **PC 動的テスト DT-PC-23 で実証** | G4 の実証 | `list` → 即座に `create` で list がclobber。逆順でも同様 |

### 5.2 課題と受入シナリオの影響マッピング

| ID | P1 | S1 | P3 | S2 | P5 | S3 | P6 | S4 | P7/S5 | スマホ主導 |
|---|---|---|---|---|---|---|---|---|---|---|
| G1 | — | — | — | — | — | — | — | — | — | — |
| G2 | — | — | — | — | — | — | — | — | — | — |
| G3 | — | — | — | — | — | — | — | — | — | — |
| G4 | — | — | — | — | — | — | — | — | — | **同時操作時** |
| G5 | — | — | — | — | — | — | **P6** | — | — | **delete** |
| G6 | — | **S1** | — | **S2** | — | **S3** | — | **S4** | — | **全 SSH** |
| G7-G12 | — | — | — | — | — | — | — | — | — | — |
| G13 | — | **S1** | — | **S2** | — | **S3** | — | **S4** | — | **全 SSH**（Profile 設定漏れ時） |
| G14 | — | — | — | — | — | — | — | — | — | **delete 異常系** |
| G15-G17 | — | — | — | — | — | — | — | — | — | — |

### 5.3 優先度判定

| 優先度 | ID | 理由 |
|---|---|---|
| **P0-DP** | G6 | アーキテクチャ前提。broker の必要性自体が未検証。結果次第で SSH 全経路の設計が変わる |
| **P1** | G5 | 削除系の受入シナリオ (P6, スマホ delete) に直接影響。verify で緩和されているが zellij 側の挙動が不安定 |
| **P2** | G4 | 同時操作の edge case。日常では低確率だが、2 端末同時操作は受入シナリオの本質 |
| **P1** | G13 | `ZELLIJ_SOCKET_DIR` 未設定でセッション不可視。SSH Profile 設定漏れで全操作失敗。ランチャー内では設定済みだが SSH 環境の保証が必要 |
| **P2** | G4/G17 | IPC レース条件（PC 実証済み）。同時操作で先行リクエスト喪失 |
| **P3** | G2, G3, G7, G8, G9, G10, G11, G12, G14, G15, G16 | 受入シナリオに影響なし。コード品質・保守性の課題 |

---

## 6. Layer 5 — 動的観察が必要な項目（スコープアウト一覧）

以下は静的解析では判定不能であり、実機での動的観察が必要な項目。

### 6.1 テストケース一覧

| ID | テストケース | 関連ギャップ | 前提条件 | 手順 | 期待結果 | 判定基準 |
|---|---|---|---|---|---|---|
| DYN-01 | SSH direct `list-sessions` | G6 | `ZELLIJ_SOCKET_DIR` 統一済み、broker 稼働、PC 側にセッション存在 | SSH 接続し `zellij list-sessions --short --no-formatting` を直接実行 | PC と同一のセッション一覧が返る | 一覧が一致 → broker の list 仲介は不要。空/エラー → ACL ブロック確認 |
| DYN-02 | SSH direct `kill-session` / `delete-session` | G5, G6 | DYN-01 の結果に依存。テスト用セッション作成済み | SSH から `zellij kill-session <test>` → `zellij delete-session <test> --force` | セッションが削除される | PC 側 `list-sessions` で消失確認。exit code 記録 |
| DYN-03 | Broker IPC レイテンシ | G4 | 実 SSH 接続（Termius 等）、broker 稼働 | SSH から `Send-BrokerRequest` 相当の操作を実行し往復時間を計測 | < 2s で応答 | 計測値が 2s 以内。タイムアウト (10s) に対する余裕度 |
| DYN-04 | Concurrent SSH create + list | G4 | SSH セッション 2 つ同時接続 | セッション A から `create <name>`、セッション B から `list` をほぼ同時に実行 | 両方が正しいレスポンスを得る | request ファイルの上書きが発生するか。発生時の挙動記録 |
| DYN-05 | `zellij attach` ハング再現性 | G6 | SSH 経由、既存セッションあり | SSH から `& zellij attach <name>` を foreground 実行 | TUI が描画される | 描画開始までの時間。5s 以上は hang 判定。Ctrl+C で脱出可能か |
| DYN-06 | スマホ delete → PC リスト即時反映 | G5 | 両端末接続済み、テストセッション存在 | スマホ [d] で削除 → PC [e] で一覧確認 | PC 一覧から消失 | broker delete verify + PC direct list の整合性 |
| DYN-07 | Emergency reset の SSH 側影響 | — | PC + SSH 両方接続、セッション内 | PC から `[r]` → emergency reset 実行 | 全 zellij kill | SSH 側の接続が切断されるか。切断後に再接続可能か |
| DYN-08 | State file 同時変更 | G8 | PC と SSH 同時接続 | PC: create session A、SSH: delete session B をほぼ同時に | 両操作成功、state 破損なし | launcher_state.json が valid JSON、両操作が反映。ロックタイムアウト時の挙動記録 |
| DYN-09 | 受入テスト全 10 ステップ（スマホ主導） | All | broker 稼働、PC idle | スマホメインテストの全ステップ実行 | 全ステップ pass | 各ステップの成否を個別記録 |

### 6.2 テスト実行順序の推奨

```
DYN-01 (SSH direct list)
  ├→ [ACL ブロック確認] → DYN-03, DYN-04 (broker 系テスト)
  │                       → DYN-05 (attach テスト)
  │                       → DYN-09 (全ステップ)
  └→ [ACL なし] → G6 解消。broker 不要の可能性 → アーキテクチャ再検討
                  → DYN-02 (direct delete テスト)
```

DYN-01 の結果が後続全テストの前提を決定するため、最初に実施すべき。

---

## 7. 文書間トレーサビリティ

### 7.1 参照した並行文書

| ファイル | 日付 | エージェント | 主な貢献 |
|---|---|---|---|
| `20260325__zellij_shared_session_analysis__ClaudeCode.md` | 2025-03-25 | Claude Code | PC 動的テスト結果（probe hang 証明）、静的分析 Phase A-F |
| `20260325__zellij_shared_session_analysis__CursorComposer.md` | 2025-03-25 | Cursor | 7 フェーズ調査、DP-BROKER-SCOPE 定義、Phase G 統合計画 |
| `20260326__zellij_shared_session_analysis__Codex.md` | 2025-03-26 | Codex | PC 限定動的テスト（create/delete/probe の実挙動検証） |
| `20260326__zellij_final_plan_review__iridescent_axis.md` | 2025-03-26 | — | 最終コード修正計画レビュー（ラウンド 3） |
| `20260325__zellij_launcher_attach_hang_recovery_handoff.md` | 2025-03-25 | — | attach hang 問題の根本原因調査と回復手順 |
| `20260324__zellij_repo_publish_prep_alignment.md` | 2025-03-24 | — | リポジトリ公開準備 |
| `20260324__zellij_windows_native_shared_session_poc.md` | 2025-03-24 | — | 初期 PoC 記録 |

### 7.2 本文書と他文書の差分・補完関係

| 観点 | 既存文書 | 本文書の追加価値 |
|---|---|---|
| 受入シナリオ定義 | 暗黙的（各文書で断片的に言及） | L2 として明文化、10 ステップ+双方向 |
| 関数→シナリオ マッピング | CursorComposer が部分的に実施 | 全 45 関数×全 10 ステップの完全マッピング |
| 責務分類 | なし | CORE/SUPPORT/RECOVERY/PERIPHERAL の 4 層分類 |
| クリティカルパス | 各文書が個別関数を追跡 | シナリオ単位のエンドツーエンド call chain |
| ギャップ統合 | 3 エージェントが各自で列挙 | G1-G11 として統合、優先度付け、影響マッピング |
| 動的観察要件 | 各文書が "要検証" と記載するのみ | DYN-01〜09 として構造化、判定基準・実行順序付き |
| 新規発見 | — | G11（Broker ヘッダーの delete 未記載）、`Test-ZellijSessionExists` の呼出元不明確 |

---

## 8. PC 動的テスト結果

PC 上で実行可能な動的テストの結果。zellij 0.44.0, Windows 11, コミット 8edee05。
テスト環境: Claude Code bash シェル（非対話コンテキスト）。

### 8.1 テスト結果一覧

| ID | テスト内容 | 結果 | 発見事項 |
|---|---|---|---|
| DT-PC-01 | Broker 生存確認 | **PASS** | PID 37876, pwsh, heartbeat 鮮度 < 1s |
| DT-PC-02 | `create --create-background` + 即時 list | **PASS** | exit 0, セッション即時可視 |
| DT-PC-03 | create 冪等性（既存に再 create） | **PASS** | exit 0, セッション重複なし |
| DT-PC-04 | 2 つ目セッション作成 | **PARTIAL** | 作成成功だが先行セッション消失 → DT-PC-12 で原因判明 |
| DT-PC-05 | セッション消失調査 | **INFO** | `ZELLIJ_SOCKET_DIR` 未設定が原因（DT-PC-12 へ） |
| DT-PC-06 | セッション作成 + 即時確認 | **PASS** | 273ms で作成完了、即座に可視 |
| DT-PC-07 | 既存セッションへの action | **FAIL** | `ZELLIJ_SOCKET_DIR` 未設定で "no active session"。DT-PC-13 で再テスト |
| DT-PC-08 | 非存在セッションの kill/delete exit code | **INFO** | kill: exit 1 "not found", delete: exit 2 "not found", delete(without --force): exit 2 "not found" |
| DT-PC-09 | ゾンビ `main` への kill | **N/A** | `ZELLIJ_SOCKET_DIR` 未設定でゾンビ誤検出。DT-PC-13 で `main` は正常と判明 |
| DT-PC-09b | ゾンビ `main` への delete --force | **CRITICAL** | "successfully deleted" exit 0 だが**プロセスもメタデータも残存**（`ZELLIJ_SOCKET_DIR` 未設定環境での挙動） |
| DT-PC-10 | プロセスコマンドライン調査 | **INFO** | `zellij --server .../contract_version_1/<name>` 形式で実行 |
| DT-PC-11 | Broker IPC list | **PASS** | `OK:list:main,pcdyn_local_121625`, 514ms |
| **DT-PC-12** | **`ZELLIJ_SOCKET_DIR` 影響テスト** | **CRITICAL** | **未設定: "No active sessions" / 設定済み: 全セッション可視。G13 として記録** |
| DT-PC-13 | ZELLIJ_SOCKET_DIR 設定下の action | **MIXED** | `main`: "Tab #1" exit 0（正常）。`pcdyn_local_121625`: 5s timeout（ハーフデッド） |
| DT-PC-14 | 設定下の kill/delete exit code（非存在） | **INFO** | kill: exit 1, delete: exit 2（DT-PC-08 と同一） |
| DT-PC-15 | 設定下のフルライフサイクル | **PARTIAL** | create 成功、即時 list で可視、2s 後に消失。非対話コンテキスト固有 |
| DT-PC-16 | ハーフデッド `pcdyn_local_121625` の kill+delete | **INFO** | テスト間に自然消滅。kill: "not found" exit 1, delete: "not found" exit 2。メタデータ自動クリーンアップ |
| DT-PC-17 | Broker IPC create | **PASS** | `OK:create:dt-broker-test`, 294ms。ただしセッションは即死（非対話コンテキスト） |
| **DT-PC-18** | **セッション寿命計測** | **INFO** | **TTL: ~0.7-1.2s**（非対話コンテキスト）。poll #2 (723ms) で生存、poll #3 (1224ms) で消失 |
| DT-PC-19 | Broker create 冪等性（既存 main） | **PASS** | `OK:exists:main`, 298ms |
| **DT-PC-20** | **Broker delete 非存在セッション** | **BUG** | **`OK:delete:dt-delete-ghost` — 存在しないセッションの削除を成功と報告。G14 として記録** |
| DT-PC-21 | stale .tmp + named pipe 列挙 | **INFO** | .tmp 1 件残存（G16）。named pipe 列挙は PowerShell API で失敗 |
| DT-PC-22 | Named pipe 列挙 | **FAIL** | Get-ChildItem `\\.\pipe\` で zellij パイプを発見できず |
| **DT-PC-23** | **IPC 並行リクエスト** | **BUG** | **Last-write-wins 確認。`list` → `create` で list clobber。逆順も同様。G17 として記録** |
| DT-PC-24 | 最終状態確認 | **INFO** | `main` のみ生存。state に 4 件（3 件 managed-missing）。stale .tmp 1 件 |

### 8.2 重要発見サマリ

#### `ZELLIJ_SOCKET_DIR` がセッション可視性の前提条件（G13, DT-PC-12）

`ZELLIJ_SOCKET_DIR` が未設定の場合、zellij は `GetTempPath()` を使用してソケットディレクトリを決定する。
異なるコンテキスト（デスクトップ vs SSH vs bash）で `GetTempPath()` が異なるパスを返すと、セッションが互いに不可視になる。

ランチャー (L9) とブローカー (L33) は明示的に `$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'` を設定しているため、
ランチャー経由の操作では問題にならない。ただし SSH 側の PowerShell Profile で同変数が設定されていることが前提条件。

#### 非対話コンテキストでのセッション寿命（DT-PC-18）

`--create-background` で作成されたセッションは、内部で pwsh.exe を起動する。
非対話コンテキスト（Claude Code bash / Task Scheduler hidden window）では、pwsh.exe が入力待ちなく即座に終了するため、セッション寿命は ~1 秒。

実ランチャーでは `Start-ManagedCreateAndAttach` が create 直後に `& zellij attach` で foreground 接続するため、
セッションは対話的クライアントに引き継がれて維持される。**ただし broker 経由の SSH create では、SSH クライアントが attach するまでの間にセッションが消失するリスクがある**（DYN-05 で検証が必要）。

#### Broker IPC の実測レイテンシ

| 操作 | レイテンシ |
|---|---|
| list | 514ms |
| create (新規) | 294ms |
| create (既存 = exists) | 298ms |
| delete (非存在) | 749ms |

全操作が 1s 以内。タイムアウト (10s) に対して十分な余裕。

#### `delete-session --force` のゾンビ耐性不足（G5 実証）

`ZELLIJ_SOCKET_DIR` 未設定環境で `delete-session main --force` を実行した結果:
- "Session: 'main' successfully deleted." **exit 0** を返す
- しかし**プロセスもメタデータも残存**

正しくは `ZELLIJ_SOCKET_DIR` 設定下でテストすべきだが、この結果は `delete-session` が IPC 到達できない状況で誤って成功を報告することを示している。

---

## 9. スマホ側で検証が必要な懸案事項

以下は PC 動的テストではカバーできず、スマホ（SSH 経由）での実機テストが必要な項目。

### 9.1 最重要懸案

| ID | 懸案 | 根拠 | 影響 | テスト手順 |
|---|---|---|---|---|
| **PHONE-01** | SSH 環境での `ZELLIJ_SOCKET_DIR` 設定確認 | G13: 変数未設定でセッション不可視 | 全 SSH 操作が失敗 | SSH 接続後 `echo $env:ZELLIJ_SOCKET_DIR` で確認。未設定なら Profile に追加 |
| **PHONE-02** | SSH direct `list-sessions`（broker 不要か） | G6: named pipe ACL 前提未検証 | broker の必要性が変わる | SSH 接続し `$env:ZELLIJ_SOCKET_DIR` 設定下で直接 `zellij list-sessions` |
| **PHONE-03** | SSH `zellij attach` の TUI 描画 | DYN-05: attach ハング | attach 操作そのものが不可能 | SSH 接続し `zellij attach main` → TUI が描画されるか。5s 以上はハング判定 |
| **PHONE-04** | Broker create → SSH attach のタイミング | DT-PC-18: セッション TTL ~1s | SSH create → attach の間にセッション消失 | SSH から [n] で新規作成 → attach まで到達するか |

### 9.2 追加懸案

| ID | 懸案 | 根拠 | テスト手順 |
|---|---|---|---|
| PHONE-05 | SSH direct `kill-session` / `delete-session` | G5+G6: SSH からの直接削除可否 | PHONE-02 が pass の場合、SSH から直接 kill+delete |
| PHONE-06 | Broker IPC レイテンシ（実 SSH 経由） | DT-PC-11: PC ローカルは 294-749ms | SSH 接続から broker IPC の往復計測 |
| PHONE-07 | 並行 SSH リクエスト | G4/G17: last-write-wins | 2 SSH セッション同時操作 |
| PHONE-08 | Emergency reset の SSH 側影響 | DYN-07 | PC から reset → SSH 接続状態確認 |
| PHONE-09 | State file 同時変更 | G8/DYN-08 | PC create + SSH delete を同時実行 |
| PHONE-10 | 受入テスト全ステップ（スマホ主導） | DYN-09 | 全 10 ステップをスマホから実行 |

### 9.3 テスト実行順序

```
PHONE-01 (ZELLIJ_SOCKET_DIR 確認)
  └→ PHONE-02 (SSH direct list-sessions)
     ├→ [ACL ブロック] → PHONE-03 (attach) → PHONE-04 (broker create+attach)
     │                 → PHONE-06 (IPC レイテンシ)
     │                 → PHONE-10 (全ステップ)
     └→ [ACL なし] → G6 解消。PHONE-05 (direct delete) → アーキテクチャ再検討
```

PHONE-01 → PHONE-02 の結果がアーキテクチャ全体に影響するため、この順序は厳守。

---

## 10. 公式ドキュメント調査結果 — 暗黙の前提と外部依存の検証

コードベースが依存するツール・OS・ランタイムの挙動を公式ドキュメントから検証した結果。
各項目に「前提（コードが想定する挙動）」「公式見解」「乖離リスク」を記載する。

### 10.1 zellij 0.44.0

#### ZELLIJ_SOCKET_DIR（L9, L33）

| 項目 | 内容 |
|---|---|
| **前提** | デスクトップと SSH で `GetTempPath()` が異なる可能性があるため固定する（L7 コメント） |
| **公式** | Unix: `$ZELLIJ_SOCKET_DIR` → `$XDG_RUNTIME_DIR/zellij` → temp dir のフォールバック。Windows: named pipe (`\\.\pipe\...`) を使用し、`contract_version_1` ディレクトリでセッション発見。**Windows のデフォルトパスは未ドキュメント** |
| **乖離** | PowerShell 公式: `GetTempPath()` はユーザー単位でありセッション単位ではない（デスクトップと SSH で同じパスを返す）。したがって L7 コメントの前提「異なる可能性」は**根拠なし**。ただし `ZELLIJ_SOCKET_DIR` 固定は防御的設計として有効（DT-PC-12 で実証済み） |
| **リスク** | 低。固定は害がなく、未設定時の不可視問題（G13）を防ぐ |

#### `attach --create-background`（L1012, L164）

| 項目 | 内容 |
|---|---|
| **前提** | セッションがバックグラウンドで作成され、attach 前に生存する |
| **公式** | ゼロクライアントでも生存する（"ActiveDetached" 状態）。サーバープロセスはデーモン化され独立動作。Linux では `systemd-logind` がユーザーログアウト時にサーバーを kill する場合がある |
| **乖離** | PC 動的テスト（DT-PC-18）ではセッションが ~1s で消失。これは zellij の仕様ではなく、非対話コンテキストで pwsh.exe が即時終了するため。**Windows 固有の挙動であり公式ドキュメントに記載なし** |
| **リスク** | 中。broker 経由の SSH create では、セッション内 pwsh の寿命が attach タイミングに依存する |

#### `list-sessions --short --no-formatting`（L174, L128）

| 項目 | 内容 |
|---|---|
| **前提** | セッション名を改行区切りで返す。なければ exit non-0 + "No active zellij sessions" |
| **公式** | `--short`: セッション名のみ出力。`--no-formatting`: ANSI コード除去。空の場合 "No active zellij sessions found." を stderr に出力。**exit code は公式未ドキュメント**（ソースコード上は空時 exit 1） |
| **乖離** | なし。コードは "No active zellij sessions" の部分一致（L187, L134, L209）で空を検出しており堅牢 |

#### `kill-session` / `delete-session --force`（L191, L194）

| 項目 | 内容 |
|---|---|
| **前提** | kill は停止、delete は削除。非存在時のエラーを許容 |
| **公式** | `kill-session`: 非存在でエラー（exit 1）。**冪等ではない**（GitHub issue #3855）。`delete-session --force`: kill してから resurrection cache を削除。exit 0 成功, exit 1 バリデーション, exit 2 not found |
| **乖離** | コード L190 のコメント「非存在でも exit 0 を返す場合がある」は**公式と矛盾**（実測でも exit 1 確認済み）。ただしコードは `Out-Null` で結果を無視するため実害なし |

#### `on_force_close "detach"`（config.kdl L16）

| 項目 | 内容 |
|---|---|
| **前提** | SSH 切断時にセッションが detach（維持）される |
| **公式** | SIGTERM/SIGINT/SIGQUIT/SIGHUP でトリガー。Ctrl+D やペイン自然終了ではトリガーされない。**Windows にはこれらの Unix シグナルが存在しない。Windows での挙動は未ドキュメント** |
| **乖離** | **HIGH**。SSH 切断時のセッション維持が保証されない可能性。ConPTY の CTRL_CLOSE_EVENT がこれに相当するかは不明 |
| **リスク** | 高。受入シナリオの根幹（スマホ切断後もセッション維持）に直結 |

#### `mirror_session false`（config.kdl L20）

| 項目 | 内容 |
|---|---|
| **前提** | PC とスマホで独立したレイアウトを持ち、互いに干渉しない |
| **公式** | フォーカス/カーソル位置のみ独立。タブ・ペイン構造は共有。ペインの作成/削除は全クライアントに影響 |
| **乖離** | 軽微。「レイアウト」という表現は正確には「フォーカス」。ペイン構造の共有はユーザーが認識すべき |

#### Windows サポート状態

| 項目 | 内容 |
|---|---|
| **公式** | 0.44.0 で Windows ネイティブ対応（ConPTY + named pipe）。既知制限: デフォルトシェルが cmd の場合がある、input regression、kill-all-sessions hang、stale session/zombie issues、マウス不整合 |
| **リスク** | 中。Windows 対応は新しく（2026-03-23 リリース）、安定性は実績不足 |

### 10.2 PowerShell 7.x

#### `Move-Item -Force` アトミック性（L305）

| 項目 | 内容 |
|---|---|
| **前提** | NTFS 同一ボリュームでのアトミックリネーム（L289 コメント） |
| **公式** | 内部で `MoveFileExW` → `ZwSetInformationFile(Rename)` を使用。同一ボリュームはメタデータ操作のみで**実質的にアトミック**。ただし **Microsoft は公式にアトミック保証を明文化していない**。`MOVEFILE_REPLACE_EXISTING` が失敗した場合、copy+delete にフォールバックする可能性がある（非アトミック） |
| **乖離** | 理論上のリスクあり。実用上は問題にならないが、ミッションクリティカルな場面では `ReplaceFile` API の方が適切（コード L290 でこれを避けた理由あり: PowerShell null-string 変換バグ） |
| **リスク** | 低（実用上） |

#### `FileStream FileShare.None`（L321-326）

| 項目 | 内容 |
|---|---|
| **前提** | 排他ロック。他プロセスは IOException で拒否される |
| **公式** | 「ファイルが閉じられるまで、このプロセスまたは他のプロセスによるファイルを開く要求は失敗する」（明示的に文書化）。**プロセス終了時（クラッシュ含む）にカーネルが自動解放** |
| **乖離** | なし。設計判断は正しく、PID ファイルロックより堅牢 |
| **リスク** | なし |

#### `Register-EngineEvent PowerShell.Exiting`（Broker L84）

| 項目 | 内容 |
|---|---|
| **前提** | Broker 終了時に PID/heartbeat ファイルをクリーンアップ |
| **公式** | **「PowerShell の制御下でセッションが終了した場合にのみ発火」**。`exit` キーワードでのみ確実に発火。**`Stop-Process`、ウィンドウ閉じ（×ボタン）、`taskkill`、プロセスクラッシュ、Ctrl+C では発火しない** |
| **乖離** | **HIGH**。Broker が異常終了した場合、PID/heartbeat ファイルが残存する。ただし heartbeat の 30 秒鮮度チェック（L56, L616）がフォールバックとして機能するため、30 秒以内に stale 検出される |
| **リスク** | 低（heartbeat によるフォールバック設計が適切に緩和している） |

#### `ConvertTo-Json -Depth`（L302）

| 項目 | 内容 |
|---|---|
| **前提** | `-Depth 8` で十分なネスト深度 |
| **公式** | デフォルト深度は **2**（危険に浅い）。超過時: PS 7.1 以降は警告を出力し、データを型名文字列に切り詰める（**サイレントなデータ損失**）。有効範囲: 0-100 |
| **乖離** | なし。`-Depth 8` は launcher_state.json の構造（最大深度 3）に対して十分 |

#### `$Host.Name`（L46）

| 項目 | 内容 |
|---|---|
| **前提** | `ConsoleHost` でなければランチャーをスキップ |
| **公式** | `ConsoleHost` = 標準 pwsh.exe（**SSH 直接シェルセッション含む**）。VS Code = `Visual Studio Code Host`。ISE = `Windows PowerShell ISE Host`。リモーティング = `ServerRemoteHost`。**正式な列挙は存在しない** |
| **乖離** | なし。SSH 経由の pwsh は `ConsoleHost` を返すため、ランチャーは正常に起動する |

#### `[Console]::IsInputRedirected`（L42）

| 項目 | 内容 |
|---|---|
| **前提** | SCP/SFTP/コマンド実行を検出して非対話セッションをスキップ |
| **公式** | パイプとファイルリダイレクトを検出。**SSH 対話セッションは PTY を模倣するため `false` を返す**。ドキュメントは極めて簡素 |
| **乖離** | なし。意図通りの動作（対話 SSH = false、SCP = true） |

#### Task Scheduler `AtLogOn`（Register-ZellijBrokerTask.ps1 L36）

| 項目 | 内容 |
|---|---|
| **前提** | ユーザーログオン時に Broker が自動起動 |
| **公式** | `AtLogOn` は **logon type 2（対話的ローカル）と type 10（RDP）でのみトリガー**。SSH ログイン（type 8: NetworkCleartext / type 3: Network）では**トリガーされない** |
| **乖離** | **HIGH**。SSH のみの環境（デスクトップログオンなし）では Broker が自動起動しない。ランチャーの `Ensure-BrokerRunning`（L627）が `Start-ScheduledTask` でフォールバック起動するが、Task Scheduler のタスク実行コンテキストがデスクトップセッションと同じかは未検証 |
| **リスク** | 中。デスクトップログオン後に SSH 接続するユースケースでは問題なし。SSH のみは想定外 |

#### `GetTempPath()`（コメント L7）

| 項目 | 内容 |
|---|---|
| **前提** | デスクトップと SSH で異なるパスを返す可能性がある |
| **公式** | 解決順序: `TMP` → `TEMP` → `USERPROFILE` → Windows ディレクトリ。**ユーザー単位であり、セッション単位ではない**。同一ユーザーのデスクトップと SSH セッションは `C:\Users\<user>\AppData\Local\Temp\` を返す |
| **乖離** | L7 コメントの前提は**誤り**。ただし `ZELLIJ_SOCKET_DIR` 固定は防御的設計として有効であり、修正の緊急性は低い |

### 10.3 Windows 11 / NTFS / OpenSSH

#### Named Pipe ACL とログオンセッション分離（G6 の根拠確定）

| 項目 | 内容 |
|---|---|
| **前提** | SSH ログオンセッションからデスクトップセッションの named pipe にアクセスできない（L2-4 コメント） |
| **公式** | Named pipe は標準 Windows DACL でアクセス制御。**DACL に Logon SID を使用している場合、クロスセッションアクセスは不可**（ログオンごとに一意の Logon SID が発行される）。**DACL に User SID を使用している場合、同一ユーザーならクロスセッションアクセス可能**。Microsoft docs: 「リモートユーザーまたは別のターミナルサービスセッションのユーザーが named pipe にアクセスすることを防ぐには、DACL に Logon SID を使用する」 |
| **乖離** | zellij が named pipe にどの DACL を設定しているかは未ドキュメント。**Logon SID 使用なら broker 必須、User SID 使用なら broker 不要の可能性**。sbt/ipcsocket PR #3 で同様の access-denied シナリオが実証されている |
| **リスク** | 高。PHONE-02 の実機テスト結果が broker の必要性を決定する |
| **出典** | [Named Pipe Security and Access Rights](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights) |

#### OpenSSH for Windows: ログオンセッションタイプ

| 項目 | 内容 |
|---|---|
| **前提** | SSH は desktop と異なるログオンセッションを作成する |
| **公式** | Windows OpenSSH sshd は **`LOGON32_LOGON_NETWORK_CLEARTEXT`（type 8）** でセッションを作成し、ユーザープロセスを **session 0（サービスセッション）** で実行。ソースコード `auth-passwd.c` で確認。公式ドキュメントには明記されていない |
| **含意** | (1) credential store アクセス不可（CMDKEY 失敗）、(2) AtLogOn トリガー非対応、(3) interactive desktop アクセス不可、(4) **Logon SID がデスクトップと異なる** → named pipe DACL 次第でアクセス制限。ただし **User SID は同一** のためファイルアクセスとプロセス管理はクロスセッションで動作 |
| **出典** | [SECURITY_LOGON_TYPE](https://learn.microsoft.com/en-us/windows/win32/api/ntsecapi/ne-ntsecapi-security_logon_type), [Win32-OpenSSH #996](https://github.com/PowerShell/Win32-OpenSSH/issues/996) |

#### OpenSSH for Windows: `SSH_CONNECTION`

| 項目 | 内容 |
|---|---|
| **前提** | SSH セッションで `$env:SSH_CONNECTION` が設定される（L153） |
| **公式** | **cmd.exe または PowerShell がデフォルトシェルの場合は設定される**。bash.exe/WSL には未設定（`WSLENV` ワークアラウンドが必要）。形式: `client_ip client_port server_ip server_port`（標準 OpenSSH 仕様）。Microsoft 公式ドキュメントには記載なし。GitHub issue #1979 (closed as completed) が唯一のリファレンス |
| **乖離** | なし（pwsh が DefaultShell であれば設定される） |
| **出典** | [Win32-OpenSSH #1979](https://github.com/PowerShell/Win32-OpenSSH/issues/1979) |

#### OpenSSH for Windows: Profile ロード

| 項目 | 内容 |
|---|---|
| **前提** | SSH ログイン時に PowerShell Profile が読み込まれ、ランチャーが自動起動する |
| **公式** | DefaultShell を PowerShell に設定した場合、対話セッションでは **Profile が読み込まれる**。`DefaultShellCommandOption` の `-NoProfile` は対話セッションでは**無視される**（32 バイトバッファ制限の制約）。PSRemoting over SSH では Profile は**明示的に非サポート** |
| **乖離** | なし（対話 SSH セッションでは意図通り Profile がロードされる） |
| **出典** | [OpenSSH Server Configuration](https://learn.microsoft.com/en-us/windows-server/administration/openssh/openssh-server-configuration), [Win32-OpenSSH #1677](https://github.com/PowerShell/Win32-OpenSSH/issues/1677) |

#### OpenSSH for Windows: PTY サポート

| 項目 | 内容 |
|---|---|
| **前提** | SSH 経由で zellij TUI が描画される |
| **公式** | Windows OpenSSH は **ConPTY**（Windows Pseudo Console）を使用。Windows 10 1809 / Server 2019 以降で利用可能。`CreatePseudoConsole` API で Unix ライクな PTY 機能を提供。UTF-8/VT シーケンス対応。**デフォルトで有効、追加設定不要** |
| **乖離** | なし（ConPTY は zellij の TUI 描画に対応） |
| **出典** | [Pseudoconsoles](https://learn.microsoft.com/en-us/windows/console/pseudoconsoles), [Introducing ConPTY](https://devblogs.microsoft.com/commandline/windows-command-line-introducing-the-windows-pseudo-console-conpty/) |

#### プロセスのクロスセッションアクセス

| 項目 | 内容 |
|---|---|
| **前提** | SSH セッションからデスクトップセッションのプロセスを検出・停止できる |
| **公式** | `Get-Process` は**全セッションのプロセスを参照可能**。`Stop-Process` は**同一ユーザーなら昇格なしでクロスセッション停止可能**。アクセス制御はプロセスのセキュリティ記述子とトークンに基づき、**セッション所属では制限されない** |
| **乖離** | なし。Emergency reset（全 zellij プロセス kill）は SSH からも動作する |
| **出典** | [Get-Process](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/get-process), [LSA Logon Sessions](https://learn.microsoft.com/en-us/windows/win32/secauthn/lsa-logon-sessions) |

#### NTFS アトミックリネーム

| 項目 | 内容 |
|---|---|
| **前提** | `Move-Item -Force` は同一ボリュームでアトミック（L289 コメント） |
| **公式** | NTFS メタデータ操作はアトミック。同一ボリュームリネームはメタデータ操作。Microsoft アーカイブブログ: 「metadata changes are atomic. Rename is such a case」。ただし **`MoveFileEx` のドキュメントに "atomic" の語は出現しない**。`ReplaceFile` API が推奨だが同様にアトミック保証の明文化なし |
| **出典** | [MoveFileExA](https://learn.microsoft.com/en-us/windows/win32/api/winbase/nf-winbase-movefileexa), [How to do atomic writes](https://learn.microsoft.com/en-us/archive/blogs/adioltean/how-to-do-atomic-writes-in-a-file) |

### 10.4 前提乖離の重大度サマリ

| 重大度 | 項目 | コード箇所 | 乖離内容 |
|---|---|---|---|
| **CRITICAL（PHONE-03 で確定）** | `on_force_close` Windows 挙動 | config.kdl L16 | Unix シグナル前提。**PHONE-03 で SSH 切断時にセッション消失を実証**。PC の timeout kill では生存するが SSH パイプ断絶では消失（§12.9→§12.11）。緩和策: `session_serialization true` |
| **HIGH** | `AtLogOn` SSH 非対応 | Register L36 | SSH logon type 8/3 ではトリガーされない |
| **HIGH** | `PowerShell.Exiting` 信頼性 | Broker L84 | Stop-Process/Ctrl+C/クラッシュで発火しない |
| **HIGH** | Named Pipe DACL: Logon SID vs User SID | config L2-4 | zellij の DACL 設定が不明。Logon SID 使用なら broker 必須 |
| **MEDIUM** | SSH session 0 制約 | Launcher L153 | NetworkCleartext type 8、session 0 実行。credential store 不可 |
| **LOW** | `SSH_CONNECTION` 設定 | Launcher L153 | pwsh が DefaultShell なら設定される（実質リスクなし） |
| **MEDIUM** | `--create-background` Windows 寿命 | Launcher L1012 | 非対話コンテキストでの即死は未ドキュメント |
| **LOW** | `GetTempPath()` コメント誤り | Launcher L7 | セッション単位ではなくユーザー単位（実害なし） |
| **LOW** | `Move-Item` アトミック保証 | Launcher L305 | 公式保証なし（実用上は安全） |
| **NONE** | `FileShare.None` ロック | Launcher L321 | 設計通りに動作。カーネルが自動解放 |
| **NONE** | `ConvertTo-Json -Depth 8` | Launcher L302 | 十分な深度 |
| **NONE** | `$Host.Name` / `IsInputRedirected` | Launcher L42,46 | 意図通りの動作 |

---

## 11. 理想設計の提唱 — 仮説検証と現状対比

### 11.1 中心仮説: Broker は不要である可能性が高い

#### 論証

**前提 1**: Named Pipe のデフォルト DACL は **User SID** を使用する（Logon SID ではない）。
- Microsoft 公式: 「Logon SID を使用するのは、リモートユーザーや別のターミナルサービスセッションのユーザーのアクセスを**防ぎたい場合**」— つまり Logon SID は**明示的に設定する場合のみ**使われる。
- デフォルト DACL は User SID + SYSTEM + Administrators で構成される。
- 出典: [Named Pipe Security and Access Rights](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights)

**前提 2**: SSH と デスクトップは **User SID が同一**。
- SSH は `LOGON32_LOGON_NETWORK_CLEARTEXT` (type 8) でログオン。**Logon SID は異なるが User SID は同一**。
- 出典: H-TEST-04（全プロセス SessionId 確認）、[SECURITY_LOGON_TYPE](https://learn.microsoft.com/en-us/windows/win32/api/ntsecapi/ne-ntsecapi-security_logon_type)

**前提 3**: zellij は汎用アプリケーションであり、Logon SID による DACL 制限を設定する動機がない。
- zellij 0.44.0 は Windows ネイティブ対応の初版（2026-03-23 リリース）。
- Terminal Services 向けの明示的なアクセス制限コードが含まれている可能性は低い。

**前提 4**: `ZELLIJ_SOCKET_DIR` が統一されていれば、同一ユーザーの異なるプロセスからセッションが見える。
- DT-PC-12 で実証: Claude Code の bash シェル（デスクトップセッションの子プロセス）から `ZELLIJ_SOCKET_DIR` 設定下で全セッションが可視。
- Broker もまた `ZELLIJ_SOCKET_DIR` を設定して動作している。

**結論**: `ZELLIJ_SOCKET_DIR` を SSH 側の Profile で確実に設定すれば、SSH から直接 `list-sessions`, `attach`, `kill-session`, `delete-session` が動作する**蓋然性が高い**。

**確信度**: 70-80%。残り 20-30% のリスクは zellij が明示的に Logon SID 制限を設定している場合。

**検証方法**: PHONE-02（SSH direct `list-sessions`）— 1 コマンドで確定可能。

#### 反論と対策

| 反論 | 根拠 | 対策 |
|---|---|---|
| コードの L2-4 コメントが ACL 問題を明示的に記述 | 開発者の実体験に基づく可能性 | ただし `ZELLIJ_SOCKET_DIR` 未設定による不可視（G13）と混同されている可能性。DT-PC-12 がこれを裏付ける |
| sbt/ipcsocket PR #3 で同様の問題が実証されている | Java の `ServerSocketChannel` は明示的に Logon SID を DACL に含める | zellij (Rust) は異なる実装。named pipe 作成時の DACL はライブラリ依存 |
| 3 エージェント全員が broker 必要と結論 | 静的分析ベース、コードのコメントを信頼 | 動的テスト（DT-PC-12）の方が信頼性が高い。コメントの前提（GetTempPath）は既に誤りと判明 |

### 11.2 理想設計: 二つのシナリオ

#### シナリオ A: Broker 不要（PHONE-02 で SSH direct access 確認）

**アーキテクチャ**: Launcher のみ。Broker、Task Scheduler 登録、IPC ファイル群を全廃。

```
[ユーザー] → [ターミナル] → [PowerShell Profile]
                                  ↓
                            [Enter-ZellijSession.ps1]
                                  ↓
                            zellij CLI（直接実行）
                            ├ list-sessions
                            ├ attach --create-background
                            ├ attach (foreground)
                            ├ kill-session + delete-session
                            └ action query-tab-names (optional)
```

| 指標 | 現状 | 理想（A） | 差分 |
|---|---|---|---|
| **ファイル数** | 4 スクリプト + config | 2 スクリプト + config | -2 ファイル（Broker, Register 廃止） |
| **関数数** | 45 | ~22 | -23 関数 |
| **行数概算** | ~2135 | ~650 | **-70%** |
| **IPC メカニズム** | ファイルベース req/res | なし | レース条件 (G4/G17) 解消 |
| **自動起動依存** | Task Scheduler AtLogOn | なし | AtLogOn SSH 非対応 (Section 10) 解消 |
| **state 管理** | launcher_state.json + lock | 同一 | 変更なし |
| **PC/SSH 分岐** | `$env:SSH_CONNECTION` で分岐 | 分岐なし（統一パス） | 条件分岐削除 |

**削除対象**:

| カテゴリ | 関数/コード | 行数 |
|---|---|---|
| Broker 全体 | Start-ZellijBroker.ps1 | 290 |
| Broker 通信 | Send-BrokerRequest, Request-Broker{List,Create,Delete}Sessions, Test-BrokerAlive, Ensure-BrokerRunning | ~190 |
| Broker 登録 | Register-ZellijBrokerTask.ps1 | 57 |
| Dead code | Test-ZellijSessionResponsive, Get-ZellijSessionNames, Test-ZellijSessionExists | ~57 |
| PERIPHERAL | Start-LauncherStateBootstrap, Resolve-MultiSessionSelection, Import-ForeignSessionAndAttach, Resolve-ManagedMissingSession | ~150 |
| RECOVERY | Repair-ZellijZombies (→ 別スクリプトへ分離可) | 194 |
| SSH 分岐ロジック | Get-RuntimeSessionNames, Start-ZellijRuntimeCreate, Remove-OneManagedSession 内の SSH 分岐 | ~50 |
| **合計** | | **~990 行削減** |

**残る CORE パス**:

```
MainLoop
├ [Enter] → Open-DefaultSession
│   ├ list-sessions (direct)
│   ├ 存在 → attach (foreground)
│   └ 不在 → create-background → verify → state add → attach
├ [e] → Select-ExistingSession
│   ├ Get-SessionInventory (list + state cross-ref)
│   └ 選択 → attach
├ [n] → New-SessionName → create → verify → state add → attach
├ [d] → Remove-ZellijSessions
│   ├ Get-SessionInventory
│   └ 選択 → kill + delete + verify → state remove
└ [b] → exit
```

#### シナリオ B: Broker 必要（PHONE-02 で ACL ブロック確認）

**アーキテクチャ**: 現状ベース + 以下の改善。

```
[PC ユーザー] → Launcher → zellij CLI (direct)
[SSH ユーザー] → Launcher → Broker (IPC) → zellij CLI (desktop 権限)

Broker 改善:
  ├ IPC: request-id 付きファイルで race condition 解消
  ├ delete: 事前存在チェック追加（G14 修正）
  ├ ヘッダーコメント: delete コマンド記載（G11 修正）
  └ クリーンアップ: heartbeat のみに依存（PowerShell.Exiting 非信頼）
```

| 指標 | 現状 | 理想（B） | 差分 |
|---|---|---|---|
| **ファイル数** | 4 + config | 4 + config | 変更なし |
| **関数数** | 45 | ~32 | -13 関数 |
| **行数概算** | ~2135 | ~1300 | **-40%** |
| **IPC** | 単一ファイル（race あり） | request-id ファイル | G4/G17 修正 |
| **自動起動** | AtLogOn のみ | AtLogOn + `Ensure-BrokerRunning` 強化 | SSH 対応改善 |

**削除対象（B でも削除可能）**:

| カテゴリ | 行数 |
|---|---|
| Dead code (G2, G9, G12) | ~57 |
| PERIPHERAL (bootstrap, foreign, managed-missing) | ~150 |
| RECOVERY → 別スクリプト分離 | ~194 |
| Watchdog 名称修正 | 0（リネームのみ） |
| **合計** | **~400 行削減** |

### 11.3 共通改善（シナリオ A/B 共通）

#### state 管理の DRY 化

**現状**: lock + read + modify + write パターンが 3 箇所にコピー（G8）。

**理想**: 汎用ヘルパーを 1 つ抽出。

```powershell
# 理想: Update-LauncherState -Operation "add session" -Mutator { param($state) ... return $state }
function Update-LauncherState {
    param([string]$Operation, [scriptblock]$Mutator)
    Invoke-WithLauncherStateLock -Operation $Operation -ScriptBlock {
        $result = Read-LauncherState
        if ($result.Status -ne 'ok') { return @{ Succeeded = $false; Reason = $result.Status } }
        $newState = & $Mutator $result.State
        $newState.updated_at = [datetime]::UtcNow.ToString('o')
        Write-LauncherStateAtomic -State $newState
        return @{ Succeeded = $true; State = $newState }
    }
}
```

#### コメント修正

| 箇所 | 現状 | 修正 |
|---|---|---|
| Launcher L7 | 「GetTempPath() が異なる可能性を回避」 | 「GetTempPath() はユーザー単位で同一だが、zellij の Windows デフォルトソケットパスが未定義のため明示的に固定する」 |
| Broker L6-9 | delete コマンド未記載 | `delete <name>` を追記 |
| Broker L190 | 「非存在でも exit 0 を返す場合がある」 | 「非存在は exit 1。Out-Null で無視」 |
| Launcher L843 | `Invoke-ZellijAttachWithWatchdog` | `Invoke-ZellijAttachForeground` にリネーム |

#### timestamp 形式統一（G15）

`managed_at` フィールドを常に ISO8601 (`[datetime]::UtcNow.ToString('o')`) で記録する。`Add-ManagedSessionRecord` の実装を確認すると、L408 で `Get-Date` を使用している箇所がロケール依存の原因。

### 11.4 現状との対比

```
                  現状                              理想 (A)
┌─────────────────────────────────┐  ┌─────────────────────────────────┐
│  Launcher (1845 行)             │  │  Launcher (~650 行)             │
│  ├ CORE: 17 関数 (740 行)       │  │  ├ CORE: 12 関数 (~400 行)      │
│  ├ SUPPORT: 16 関数 (590 行)    │  │  ├ SUPPORT: 10 関数 (~200 行)   │
│  ├ RECOVERY: 3 関数 (310 行)    │  │  └ guards + menu (~50 行)       │
│  ├ PERIPHERAL: 5 関数 (180 行)  │  │                                 │
│  └ main + guards (290 行)       │  │  repair.ps1 (~200 行, 分離)     │
│                                 │  │                                 │
│  Broker (290 行)                │  │  (不要)                         │
│  Register (57 行)               │  │  (不要)                         │
│  Install (275 行)               │  │  Install (~200 行, 簡素化)      │
├─────────────────────────────────┤  ├─────────────────────────────────┤
│  合計: ~2470 行                 │  │  合計: ~1050 行 (-57%)          │
│  IPC: ファイルベース (race あり)│  │  IPC: なし                      │
│  PC/SSH: 分岐あり              │  │  PC/SSH: 統一パス               │
│  自動起動: AtLogOn (SSH 非対応) │  │  自動起動: 不要                 │
│  ギャップ: G1-G17 (17 件)       │  │  ギャップ: ~5 件に縮小          │
└─────────────────────────────────┘  └─────────────────────────────────┘
```

### 11.5 推奨パス

```
Step 1: PHONE-02 を実行（SSH direct list-sessions）
         ↓
    ┌────┴────┐
    │ 成功    │ 失敗
    ↓         ↓
 シナリオ A  シナリオ B
 (Broker    (Broker
  廃止)      改善)
    │         │
    ↓         ↓
Step 2: 共通改善を適用
  - Dead code 削除 (G2, G9, G12)
  - PERIPHERAL 削除/分離
  - コメント修正
  - state DRY 化
  - timestamp 統一
    │
    ↓
Step 3: PHONE-03 を実行（on_force_close 検証）
  - SSH 切断時にセッションが維持されるか
  - 維持されない場合: config.kdl 調整または代替策
    │
    ↓
Step 4: 受入テスト全 10 ステップ実行（PHONE-10）
```

### 11.6 残存 DP（理想設計でも未決）

| DP | 内容 | 隔離策 |
|---|---|---|
| DP-PIPE-DACL | zellij の named pipe DACL が User SID か Logon SID か | **決定: User SID（PHONE-02 で SSH direct `list-sessions` が `main` を返した）。シナリオ A（Broker 廃止）確定** |
| DP-FORCE-CLOSE | `on_force_close "detach"` の Windows 挙動 | **PC 検証で SIGTERM 相当（timeout kill）後にセッション生存を確認（§12.9）。リスク低下**。PHONE-03 で SSH 切断時の ConPTY 挙動を最終確認 |
| DP-CREATE-TTL | `--create-background` セッションの Windows 寿命 | 対話コンテキストでのテスト（PHONE-04）。失敗時は create と attach の間隔を最小化（verify 省略） |

---

## 12. Peer Review 返答（他エージェントからの質問・フィードバックへの応答）

### 12.1 CursorComposer 稿からの質問への返答

**Q1** (CursorComposer §Peer review): broker 集約 vs Broker 不要 — G6/named pipe DACL 未確定時の扱い。ユーザー側の優先は「簡素化（A）」か「現状互換のまま IPC 強化（B）」か。

> **A1**: 本稿の立場は「PHONE-02 の 1 コマンドで分岐が確定するため、確定前に方向を固定しない」。ただし、ユーザーの核心要件は「PC のターミナルをスマホからも使う」であり、設計の複雑さ自体は要件に含まれない。**PHONE-02 成功ならシナリオ A（簡素化）が優先。失敗した場合のみシナリオ B（IPC 強化）**。DP-PIPE-DACL の隔離策は「両案の計画を保持し、PHONE-02 後に一方を破棄」。

**Q2** (CursorComposer §Peer review): GetTempPath / #4870 と ClaudeCode §10.1「L7 コメントはユーザー単位で同一」— 文字列正規化の差（RDP vs SSH）と変数未設定（G13）の混同回避。

> **A2**: 同意。3 つの独立した論点を区別する:
> - **(a) GetTempPath のセッション間差異**: 公式で否定済み（ユーザー単位）。L7 コメントの前提は誤り。
> - **(b) #4870 の文字列正規化差**: RDP 時の per-session TEMP subdirectory と 8.3 短縮名。**SSH では発生しない**（per-session TEMP は RDP/TS 専用機能）。
> - **(c) ZELLIJ_SOCKET_DIR 未設定 (G13)**: zellij Windows のデフォルトパスが未ドキュメント。
> L7 コメント修正は「(a) の否定 + (c) の防御的設計」として記述すべき。README 追記の DP 化に同意。

**Q3** (CursorComposer §Peer review): broker 集約 vs broker 不要 — PHONE-02 成功時に H-BROKER-DESKTOP は棄却されるか。

> **A3**: **棄却される**。PHONE-02 成功の場合「PC/SSH 両方 direct」が最も対称的であり、broker 集約の根拠（SSH が direct でアクセスできない）が消滅する。Appendix G の「PC direct を残すのは非対称」は、「SSH だけ broker 経由」の非対称を前提としており、両方 direct なら最大対称。

**Q4** (CursorComposer §Peer review): `on_force_close "detach"` Windows 未定義は本稿で考慮されているか。DP 追加すべきか。

> **A4**: 本稿 §10.1 で CRITICAL 判定済み、§11.6 に DP-FORCE-CLOSE として記載済み。CursorComposer §11.5 への DP 追加に同意。**PHONE-03 で検証すべき最重要項目**。

**Q5** (CursorComposer §Peer review): Transition Plan T1 の前に PHONE-02 を実施すべきか。

> **A5**: **PHONE-02 を T0.5 として T1 より前に挿入すべき**。PHONE-02 は 1 コマンド・数秒。T1 は数日規模の実装。テスト先行が費用対効果で圧倒的に有利。

**Q6** (CursorComposer §Peer review): #4870 の根本原因は RDP per-session TEMP か 8.3 短縮名か。SSH では発生しないか。

> **A6**: 上記 Q2 の回答と同一。#4870 は RDP 固有の可能性が高い。SSH では per-session TEMP subdirectory が作成されないため発生しない。`ZELLIJ_SOCKET_DIR` 固定は (c) 未ドキュメントのデフォルトパスに対する防御として有効。

### 12.2 CursorComposer フィードバックへの対応方針

| フィードバック | 対応方針 |
|---|---|
| G14 の再現条件を doc 間参照 | G14 は broker の verify ロジックが「不在 = 成功」と判定する構造的問題。事前 list の有無は無関係。実装時に broker の delete ハンドラに事前存在チェックを追加する。 |
| G17 を README に「同時 SSH 操作は非推奨」と書くか | シナリオ依存。A なら IPC 消滅で不要。B なら暫定 README 追記 + 恒久 IPC 改修の二段階。 |
| Mermaid 図との補完 | 本稿のテキストコールチェーンと CursorComposer の Mermaid は相互補完的。統合ドキュメントでは Mermaid を採用し、テキストは詳細参照用に残す。 |
| 公式調査の形式差 | ClaudeCode「前提/公式/乖離/リスク」と CursorComposer「論点 ID/一次情報/要点」は補完的。将来の統合では Codex の normative/empirical 分離を基盤にすることを推奨。 |

### 12.3 Codex 稿からの質問への返答

**Q1** (Codex Peer review via Cursor): HYP-02 採択で固定した場合、シナリオ A 側の読者が誤解しないよう DP-PIPE-DACL 未確定時は「PHONE-02 後の分岐」として明示する意図か。

> **A1**: その解釈に同意。Appendix E は PHONE-02 失敗時のシナリオ B 用設計として読むのが正確。PHONE-02 前に一方を「理想最終形」と固定すべきではない。Appendix E に「本設計は DP-PIPE-DACL が Logon SID 制限を確認した場合に採択される。User SID の場合は ClaudeCode §11.2 シナリオ A を参照」と注記があると 3 稿が整合する。

**Q2** (Codex Peer review via Cursor): §7.2 local create の timeout と ClaudeCode DT-PC-18 の整合。

> **A2**: 異なる現象を観測している可能性がある。
> - **Codex §7.2**: `attach --create-background` コマンド自体が 10s ブロック（コマンドが返らなかった）が、セッションは即座に出現。→ **コマンドのブロック現象**。
> - **ClaudeCode DT-PC-18**: コマンドは即座に返る（exit 0）が、セッションが ~1s で消失。→ **セッションの短命現象**。
> 差異の最有力仮説は `ZELLIJ_SOCKET_DIR` の設定有無。Codex §7.2 の環境で設定されていたかの確認を推奨。

### 12.4 Codex フィードバックへの対応方針

| フィードバック | 対応方針 |
|---|---|
| Appendix D Citation Rule を他稿にも転用 | 同意。Codex の normative/empirical 分離は 3 稿中で最も体系的。統合ドキュメントでは Codex 形式を基盤とする。 |
| local create の不安定さが環境依存か再評価 | §12.3 Q2 で返答済み。ZELLIJ_SOCKET_DIR 設定下での再テストで切り分け可能。 |
| Appendix I 段階移行計画 + ClaudeCode §11.5 推奨パスの統合 | **PHONE-02 を T0.5 として挿入**し、結果でシナリオ A/B を確定後に T1 以降を実行。Codex の rollback point 設計と ClaudeCode の分岐構造を組み合わせると実装順序が最も明確になる。 |

### 12.5 3 稿間の合意点（確定）

| 項目 | ClaudeCode | CursorComposer | Codex | 合意度 |
|---|---|---|---|---|
| PHONE-02 が最優先テスト | §11.5 Step 1 | §9, DYN-01 | S-01〜S-07, SPEC-003 | **完全合意** |
| attach は direct のみ（probe 廃止） | §3.2 #24-25, §5 G1-G2 | §4 CRIT-SSH-ATTACH, §11 H-ATTACH-SYMM | HYP-03 | **完全合意** |
| recovery は primary flow から分離 | §11.2 シナリオ A/B 共通 | §11 H-LAUNCHER-SIMPLE | HYP-04 | **完全合意** |
| dead code 削除 | §5 G2,G9,G12 | §4 CRIT-DEAD-HEALTH | §4.2 | **完全合意** |
| IPC レース条件は問題 | §5 G4/G17, §8.2 DT-PC-23 | §4 CRIT-IPC-RACE, DYN-03 | §4.3, HYP-05 | **完全合意** |
| `on_force_close` Windows 未定義 | §10.1 CRITICAL、`§11.6` DP-FORCE-CLOSE | §9.2・§11.5 `DP-FORCE-CLOSE`（ref）追記済（2026-03-26） | 未言及 | **クローズ（三稿で DP 追跡可能）** — 挙動確定は PHONE-03 が未実施のため **検証はオープン** |

### 12.6 3 稿間の分岐点（PHONE-02 で確定）

| 項目 | ClaudeCode | CursorComposer | Codex |
|---|---|---|---|
| Broker の要否 | 不要の蓋然性 70-80% (§11.1) | 必要前提で集約 (§11 H-BROKER-DESKTOP) | 必要前提で集約 (HYP-02) |
| State の扱い | シナリオ A: 維持、B: 維持 (§11.2) | runtime 正本化 (§11 H-LAUNCHER-SIMPLE) | runtime 正本化 (HYP-01) |
| PC の control plane | シナリオ A: direct、B: broker (§11.2) | broker 統一 (§11) | broker 統一 (HYP-02) |

分岐の解消は **PHONE-02 の 1 コマンド** に集約されている。

### 12.7 再返答（Cursor Composer・2026-03-26）— §12 への確認とクローズ

| 対象 | ステータス | コメント |
| --- | --- | --- |
| **§12.1 Q1–Q6** | **クローズ（合意）** | `PHONE-02` 先行・分岐非固定・#4870 と G13 の分離・`T-GH-4870` 備考追記済み（CursorComposer §10）と整合。Q3 は CursorComposer §11 を「PHONE-02 成功時は H-BROKER-DESKTOP を棄却しうる」旨へ次回文言調整可（任意）。 |
| **§12.2 フィードバック** | **クローズ（方針合意）** | G14 は実装時 issue。G17 README 文言はシナリオ A/B 依存で保留。形式統合は統合ドキュメント時で可。 |
| **§12.3–12.4** | **クローズ** | Codex 脚注・T0.5 挿入は Codex 稿改稿で対応予定（実施はオープン）。 |
| **§12.5 表** | **更新済** | `on_force_close` 行を CursorComposer 追記反映に更新。 |

### 12.8 全論点最終クローズ判定（Claude Code・2026-03-26）

3 稿間の全返答ラウンドを経て、以下の最終状態を確認する。

| # | 論点 | 状態 | 次のアクション |
|---|---|---|---|
| 1 | Broker 要否 | **CLOSED→PHONE** | PHONE-02 + 04 + 05 で判定。エージェント間議論は収束 |
| 2 | runtime 正本化 | **CLOSED→実装 DP** | 方針合意。degraded UX は実装時判断 |
| 3 | attach direct のみ | **CLOSED** | 3 稿完全合意。即実装可 |
| 4 | recovery 分離 | **CLOSED** | 3 稿完全合意。即実装可 |
| 5 | IPC request-id | **CLOSED** | B 案専用。A 案では消滅 |
| 6 | on_force_close Windows | **CLOSED→PHONE-03** | DP-FORCE-CLOSE として 3 稿に記録済み |
| 7 | GetTempPath コメント | **CLOSED** | (a)(b)(c) 区別に合意。README で分離記述 |
| 8 | dead code 削除 | **CLOSED** | 3 稿完全合意。即実装可 |
| 9 | Transition 順序 | **CLOSED** | PHONE-02 を T0.5 として先行 |
| 10 | §7.2 vs DT-PC-18 | **CLOSED** | 別事象として確定 |
| 11 | G14 broker delete | **CLOSED** | 事前存在チェック追加（B 案のみ） |
| 12 | normative/empirical | **CLOSED** | Codex 形式を基盤に統合 |

**エージェント間で追加議論の余地がある論点: なし。**

全論点は以下の 3 カテゴリに収束:
- **即実装可**（#3, #4, #7, #8）: PHONE テスト不要。共通改善として着手可能
- **PHONE テスト待ち**（#1, #6）: 実機テストの結果で確定。ただし #6 は §12.9 の PC 検証でリスク低下
- **実装時 DP**（#2, #5, #9, #11, #12）: 方針合意済み。詳細は実装フェーズで判断

### 12.9 追加 PC 検証（2026-03-26）

#### DP-FORCE-CLOSE: attach → 強制 kill 後のセッション生存

| 手順 | 結果 |
|---|---|
| `zellij list-sessions` (before) | `main` (exit 0) |
| `timeout 2 zellij attach main` | TUI 描画後、2s で timeout kill (exit 124) |
| `zellij list-sessions` (after) | `main` (exit 0) — **セッション生存** |
| `zellij --session main action query-tab-names` (after) | `Tab #1` (exit 0) — **正常応答** |
| サーバープロセス | PID 16320 — **健在** |

**結論（当時）**: `on_force_close "detach"` は Windows PC 上で `timeout` (SIGTERM 相当) によるクライアント強制終了後もセッションを維持する。~~当初 CRITICAL と判定していたリスクは LOW に降格~~。

**§12.11 で覆された**: PHONE-03 で SSH 切断後にセッションが消失。**LOW 降格は誤判断だった**。

**誤判断の原因**: `timeout` kill（プロセスへの正常終了シグナル）と SSH 切断（ConPTY パイプ断絶）は **異なる終了パス** である。PC テストは前者しか検証しておらず、後者の代替にならなかった。§10.1 の公式ドキュメント調査時点で CRITICAL と判定していた根拠（Windows に Unix シグナルが存在しない）の方が正しかった。

**教訓**: 動的テストでリスク降格する場合、**終了メカニズムが対象シナリオと同一であること** を確認すべき。異なるメカニズム（正常終了 vs パイプ断絶、デスクトップ vs SSH）での肯定結果は、リスク降格の根拠にならない。

#### DP-ATTACH-UX: attach 失敗時の現在の挙動

| ケース | 挙動 | exit code |
|---|---|---|
| 非存在セッションへの attach | "No session with the name '...' found!" — 即座に返る | 1 |
| 既存セッションへの attach（非対話） | TUI が描画される。kill で正常に切断 | 124 (timeout) |

**結論**: attach 失敗の UX は既に明確（即時エラーメッセージ + exit 1）。ランチャーが追加のエラーハンドリングを行う必要性は低い。

### 12.10 PHONE-02 結果（2026-03-26、ユーザー報告）

| 項目 | 結果 |
|---|---|
| テスト | SSH 接続から `$env:ZELLIJ_SOCKET_DIR` 設定下で `zellij list-sessions --short --no-formatting` |
| 応答 | **`main` が返った** |
| 意味 | SSH ログオンセッション（type 8, session 0）から named pipe 経由で zellij サーバーにアクセス可能 |

#### 確定事項

- **DP-PIPE-DACL → 決定**: zellij の named pipe DACL は **User SID**（Logon SID 制限なし）。SSH と デスクトップで同一ユーザーなら相互アクセス可能。
- **シナリオ A（Broker 廃止）確定**: Broker は named pipe ACL 回避のために存在したが、その前提が崩れた。`ZELLIJ_SOCKET_DIR` 統一が唯一の要件。
- **ClaudeCode §11.1 の仮説（Broker 不要、確信度 70-80%）→ 確認**。確信度 100%。
- **CursorComposer H-BROKER-DESKTOP → 棄却**。
- **Codex HYP-02 → 棄却**。

#### 波及

| 項目 | 変更 |
|---|---|
| Broker（Start-ZellijBroker.ps1, 290 行） | **全廃** |
| Register-ZellijBrokerTask.ps1（57 行） | **全廃** |
| Launcher の broker 通信コード（~190 行） | **全廃** |
| Launcher の SSH 分岐ロジック（~50 行） | **全廃** |
| IPC ファイル群（create-request.txt 等） | **全廃** |
| Task Scheduler 登録 | **不要** |
| G4/G17（IPC レース条件） | **消滅** |
| G14（broker delete false positive） | **消滅** |
| G11（broker ヘッダーコメント不整合） | **消滅** |
| Install スクリプトの broker 関連処理 | **削除** |

### 12.11 PHONE-03/04/05 結果（2026-03-26、ユーザー実機テスト）

#### PHONE-03: SSH 切断後のセッション生存 — **FAIL**

| 手順 | 結果 |
|---|---|
| スマホから `zellij attach main` | **成功**（TUI 表示） |
| Termius を強制終了（アプリスワイプ） | SSH 切断 |
| 再接続後 `zellij list-sessions` | **`No active zellij sessions found.`** |
| PC 側から確認 | `main` 消失。PID 16320 不在。`testphone` のみ存在（PHONE-04 で別途作成） |

**結論**: `on_force_close "detach"` は **Windows の SSH 切断（ConPTY パイプ断絶）では機能しない**。クライアントが 0 になった時点でセッションが終了する。

**PC 側の §12.9 との矛盾**: PC では `timeout` kill 後にセッションが生存した。差異の原因は:
- PC: `timeout` は子プロセス（zellij client）に SIGTERM 相当を送る → client が正常終了 → server は client の切断を「detach」として処理
- SSH: ConPTY の出力パイプが断絶 → zellij client が異常終了 → server が「force close」として処理するが、**Windows にはSIGHUP がなく、`on_force_close` のトリガーメカニズムが欠落**している可能性

**影響**: 受入シナリオの根幹（「電車の中でスマホを使い、自宅に戻って PC で続ける」）が成立しない。**最重要課題**。

**緩和策候補**:
1. `session_serialization true` を config.kdl に追加（zellij の resurrection cache でセッション復元可能に）
2. PC 側でセッションに常時 attach しておく（実用的ではない）
3. zellij upstream に Windows 向け `on_force_close` 対応を要請
4. ランチャー側で PC からの背景 attach プロセスを維持（workaround）

#### PHONE-04: SSH からの create+attach — **PARTIAL**

| 手順 | 結果 |
|---|---|
| ランチャー [n] からの作成 | **ハング**（現行コードが broker 経由で create しようとするため） |
| 手動 `attach --create-background` + `attach` | **成功**（TUI 表示） |

**結論**: SSH direct の create+attach は**動作する**。ランチャーの SSH 分岐（broker 経由）を direct に切り替えれば解消。シナリオ A の設計方針と合致。

#### PHONE-05: SSH からの direct delete — **PASS**

| 手順 | 結果 |
|---|---|
| `kill-session phone-test` | `No session named "phone-test" found.` (exit 1) |
| `delete-session phone-test --force` | `Session: "phone-test" successfully deleted.` (exit 0) |
| `list-sessions` | 消失確認 |

**結論**: SSH direct delete は**動作する**。`kill-session` が "not found" を返す点は PC テスト（DT-PC-09）と同一挙動。`delete-session --force` が実質的に削除を行う。

#### 3 テストの総合判定

| テスト | 判定 | アーキテクチャ影響 |
|---|---|---|
| PHONE-03 | **FAIL** | `on_force_close` Windows 未対応が確定。**session_serialization による緩和が必須** |
| PHONE-04 | **PASS**（手動） | Broker 不要が再確認。ランチャー改修でハング解消 |
| PHONE-05 | **PASS** | Direct delete は SSH でも動作 |

#### DP-FORCE-CLOSE 更新

**§12.9 の PC 検証では LOW に降格したが、PHONE-03 の結果により再度 HIGH に昇格。**

ただし以下の 2 点で当初の CRITICAL よりは軽減:
1. PC 側からの操作（直接 attach/detach）ではセッションが維持される
2. `session_serialization true` で resurrection cache による復元が可能（公式サポート機能）

**推奨対応（当初）**: config.kdl に `session_serialization true` を追加。

**追加調査結果（§12.12）**: resurrection cache の実態を調査した結果、`main` セッションの cache ディレクトリは存在するが**中身が空**。`zellij attach main` は "not found" を返し、**resurrection は機能しなかった**。

原因として考えられるのは:
1. SSH 切断が serialization 完了前にセッションを kill した
2. Windows 0.44.0 で `session_serialization` のデフォルト値が実質 `false`
3. Windows 実装で serialization 自体が不完全

**実用的な緩和策の再評価**:
- `session_serialization true` を明示的に設定し、`serialization_interval` を短く設定すれば、定期保存が行われ、SSH 切断時点の最新保存から復元できる可能性がある（**要検証**）
- ランチャーの `Open-DefaultSession` は既にセッション不在時に新規作成する設計。プロセス状態の喪失を許容するなら、**現行の動作で受入シナリオは成立する**（「同じ名前のセッションが再作成される」）

### 12.12 Resurrection cache 調査（2026-03-26）

PHONE-03 で消失した `main` セッションの resurrection 可能性を調査。

| 項目 | 結果 |
|---|---|
| `session_serialization` 設定 | 未設定。dump-config コメントは「default: true」と記載 |
| `main` cache ディレクトリ | 存在するが**空**（session-metadata.kdl なし） |
| `zellij attach main` | "No session with the name 'main' found!" (exit 1) — **resurrection 不可** |
| `list-sessions`（detail） | active session のみ表示。EXITED/dead 表示なし |

**cache の有無パターン**:

| session-metadata.kdl あり | session-metadata.kdl なし |
|---|---|
| cleantest, codex_20260326_b, dt-race, e, skill_mtgNote_update_claude, smp, smpfromtest, testCursorDemon, testphone | brokertest, dt-lifecycle, dt-pc-imm, dt-pc-test, dt-pc-test2, dt-ttl-test, healthtest, **main**, PCfordel, PCtest, phone04-test, smptest, test, test1 |

**所見**: metadata の有無と session の寿命には明確な相関がない（`dt-race` は短命だが metadata あり、`main` は長命だが metadata なし）。SSH 切断による abrupt termination が serialization を妨げた可能性が高い。

### 12.13 要件再整理: PHONE-03 は実運用で発生しない（2026-03-26）

**ユーザーの実際の使い方**: PC で Claude Code / Codex のセッションを動かしており、スマホはそのターミナルを見る/操作するためのサブ端末。

```
[PC: Windows Terminal] ──attach──→ [zellij server: session "main"]
                                         ↑
[スマホ: SSH/Termius] ──attach──→────────┘（2人目の client）
```

この構成では:
- PC 側 client が**常に attach 状態**
- スマホが切断しても **PC client が残る** → session は生存
- Claude Code / Codex のプロセスは中断されない

**PHONE-03 の消失は「スマホが唯一の client」だった特殊条件で発生**。通常運用（PC がホーム）では:
- スマホ切断 → session 生存（PC client あり）
- PC を閉じる → 正常 detach → session 生存（`on_force_close "detach"` は PC の正常終了では動作する, §12.9 で実証）
- 両方閉じる → session 消失の可能性あり（edge case）

**DP-FORCE-CLOSE の最終評価**: **クローズ。対応不要。**

ユーザー判断（2026-03-26）: 「PC 側がないのにスマホ側だけセッションが残る方がむしろ不整合。PC が主、スマホが従。主がいなければセッションが死ぬのは正しい挙動。」

したがって:
- スマホ単独時の切断→消失は**望ましい挙動**（同期の一貫性）
- `session_serialization true` → **不要**
- `on_force_close` の Windows 対応 → **不要**
- DP-FORCE-CLOSE → **クローズ（Won't Fix）**

---

## ChangeLog

- 2026-03-26: 初版作成。5 層トレーサビリティ静的解析。コミット 8edee05 時点の Enter-ZellijSession.ps1 (1845行) + Start-ZellijBroker.ps1 (290行) を対象。3 エージェント並行分析を統合し、独自発見 G11, G12 を追加。動的観察 9 件をスコープアウト。
- 2026-03-26: 検証エージェントにより全 45 関数の網羅性・行番号一致を確認。`Test-ZellijSessionExists` も dead code と判明し G12 追加。
- 2026-03-26: PC 動的テスト 24 件実施（DT-PC-01〜24）。新規ギャップ 5 件追加（G13〜G17）。ZELLIJ_SOCKET_DIR がセッション可視性の前提条件であることを発見（G13）。Broker IPC レース条件を実証（G17）。Broker delete の非存在セッション false positive を発見（G14）。スマホ側検証懸案 10 件（PHONE-01〜10）を追記。
- 2026-03-26: 公式ドキュメント調査（Section 10）。zellij 0.44.0 + PowerShell 7.x + Windows/OpenSSH の暗黙前提を検証。CRITICAL: `on_force_close` の Windows 挙動が未定義。HIGH: `AtLogOn` が SSH で非対応、`PowerShell.Exiting` の信頼性不足。`GetTempPath()` はユーザー単位であり L7 コメントの前提は誤り（実害なし）。Windows/OpenSSH 調査完了: Named Pipe DACL は Logon SID vs User SID がキー。SSH は session 0 / type 8 で実行。ConPTY は標準で利用可能。Profile ロードは対話セッションで動作確認。クロスセッション プロセス管理は同一ユーザーで動作。
- 2026-03-26: 理想設計提唱（Section 11）。中心仮説「Broker は不要（確信度 70-80%）」を提唱。根拠: Windows デフォルト DACL は User SID（Logon SID ではない）、DT-PC-12 で ZELLIJ_SOCKET_DIR 統一によるセッション可視を実証、L7 コメントの GetTempPath 前提は誤り。シナリオ A（Broker 廃止, -57% コード削減）とシナリオ B（Broker 改善, -40%）の二案を提示。PHONE-02 の 1 コマンドで分岐確定。共通改善（dead code 削除, DRY 化, コメント修正, timestamp 統一）を定義。
- 2026-03-26: Peer review 追記（Cursor Composer: Codex / CursorComposer 稿との突合・質問）。
- 2026-03-26: Peer Review 返答追記（Section 12）。CursorComposer からの質問 6 件 + フィードバック 4 件、Codex からの質問 2 件 + フィードバック 3 件に返答。3 稿間の合意点 5 件（PHONE-02 最優先、attach direct、recovery 分離、dead code 削除、IPC race）と分岐点 3 件（Broker 要否、State 扱い、PC control plane）を整理。分岐は PHONE-02 の 1 コマンドに集約。
- 2026-03-26: §12.5 表の `on_force_close` 行を更新（CursorComposer 稿追記反映）。§12.7 再返答（Cursor Composer）を追記。末尾 Codex 返答への再返答を追記。
- 2026-03-26: §12.8 全論点最終クローズ判定。エージェント間 12 論点全てがクローズ（即実装可 4 件 / PHONE 待ち 2 件 / 実装時 DP 6 件）。追加議論の余地なし。Codex 稿・CursorComposer 稿にも最終返答を追記。
- 2026-03-26: §12.9 追加 PC 検証。DP-FORCE-CLOSE: attach→timeout kill 後にセッション生存を確認（~~CRITICAL→LOW に降格~~ → §12.11 で覆され HIGH に再昇格。PC テストは SSH 切断の代替にならないという教訓を記録）。DP-ATTACH-UX: 非存在セッションへの attach は即時エラー（追加ハンドリング不要）。
- 2026-03-26: §12.10 **PHONE-02 結果記録（ユーザー報告: `main` が返った）**。DP-PIPE-DACL 決定: User SID。**シナリオ A（Broker 廃止）確定**。CursorComposer H-BROKER-DESKTOP・Codex HYP-02 棄却。Broker 関連コード ~590 行 + 2 ファイルが全廃対象。G4/G14/G17 消滅。
- 2026-03-26: §12.11 **PHONE-03/04/05 結果記録**。PHONE-03 **FAIL**: SSH 切断でセッション消失（`on_force_close "detach"` Windows 未対応確定、DP-FORCE-CLOSE → HIGH に再昇格）。PHONE-04 **PASS**: SSH direct create+attach 成功（ランチャーはハング=broker 経路が原因）。PHONE-05 **PASS**: SSH direct delete 成功。
- 2026-03-26: §12.12 Resurrection cache 調査。`main` の cache ディレクトリは空、resurrection 不可。session_serialization の Windows 実態が不明。`session_serialization true` + 短い `serialization_interval` の明示設定と検証が必要。
- 2026-03-26: §13.1 エージェント実施済み検証（V-G13-LOCAL, V-G12-GREP）。§14 ユーザー向けクローズドクエスチョン（正本は CursorComposer 稿）。Cursor Composer 最終返答（他エージェント判定への全面同意）。
- 2026-03-26: ユーザー決定を §14 に反映（broker 廃止予定・README 文面許可・state 移行許容・U-G14 該当外）。正本は CursorComposer 稿メタ・ユーザー決定表。
- 2026-03-26: Codex thread closure **open** 陳腐化。**Cursor Composer 事後整理**（`DP-FORCE-CLOSE` / broker 分岐クローズ、`DP-ATTACH-UX` 継続）。§12.13 と U-SERIAL の **DP 注意**追記。G12 grep 再確認。

---

## Peer review（追記）

**レビュアー**: Cursor Composer（`20260326__zellij_req_code_map__CursorComposer.md` 担当・2026-03-26）

### 質問・確認したい点

- **§11.1「Broker 不要の蓋然性」** と **Codex Appendix E HYP-02（最終形で PC も broker）** は、**PHONE-02 が成功した場合**でも「運用上 broker を残す」設計判断が残る。本稿シナリオ A を **推奨パス Step 1 の唯一の分岐**とする意図でよいか、それとも **HYP-02 は Codex 側で改稿予定**か確認したい。
- **`Test-ZellijSessionExists`（G12）** は表 3.2 で「要注意」とあるが **dead code** とも記載される。呼び出し探索を **「本リポジトリ全体 grep」**まで拡げたうえで、**削除候補で一本化**してよいか。
- **§10.1 GetTempPath と L7 コメント**の訂正は、**GitHub #4870 型のパス文字列不一致**（CursorComposer §10 **T-GH-4870**）とは別軸。**「ユーザー単位で同一」でも zellij 内部の canonicalize 差で pipe 名がずれる**ケースを README に 1 文残す案は、本稿の「コメント誤り」単純置換と両立するか整理したい。

### フィードバック

- **5 層トレーサビリティ（Layer 1–5）**と **G1–G17 / DT-PC-\*** の対応は、Codex の D-xx / CursorComposer の DYN-xx より **実測 ID が細かく**追試しやすい。
- **G14 / G17** はそれぞれ **broker の verify 意味論**と **IPC 競合**として独立。CursorComposer §8.3（単一クライアント順序）・§11 **DP-BROKER-IPC-V2** と整合。
- **§10 `on_force_close` の CRITICAL** は本稿独自の強い指摘。CursorComposer §9・§11（attach upstream）では **明示的に未検証**に留めているため、**PHONE-03** の結果を三稿の ChangeLog か §9 に横展開すると追跡しやすい。

---

## 返答（Cursor Composer・2026-03-26）— 本稿 Peer review への回答

### Cursor Composer がレビューで投げた質問への回答（本稿側・整合）

- **HYP-02（Codex）と PHONE-02 後も broker を残すか**  
  **Codex Appendix E は PHONE-02 後に改稿されうる**（Codex follow-up 明記）。本稿 §11 は **「シナリオ A を Step 1 の唯一分岐とする」**のではなく、**PHONE-02 が失敗した場合はシナリオ B**、成功した場合のみ **シナリオ A を「再評価」**としてよい。**HYP-02 の自動採択はしない**（証拠不足のため）。

- **`Test-ZellijSessionExists`（G12）**  
  **対応方針**: リポジトリ全体で **参照ゼロなら dead code** とし、**削除はコードオーナー合意の DP**（本 doc では削除しない）。表 3.2 は **「dead code（要注意: 将来削除時は grep 再確認）」**に一本化する改稿を推奨。

- **GetTempPath / L7 と #4870**  
  **両立する**。L7 の **「ユーザー単位同一」は MS 一般論**として正しつつ、**#4870 は「表記・canonicalize・別セッション temp」**の合成問題として **別段落**（README）に書く。本稿 §10.1 の訂正は **「コメントの一般論と zellij 側の pipe 名生成の差を混同しない」**という位置づけでよい。

### フィードバックへの対応方針（Claude Code 稿）

| 項目 | 対応方針 |
| --- | --- |
| 5 層・DT-PC | 本稿を **現状正本**として維持。追試は CursorComposer / Codex の D-ID と **表で対照**（別表はユーザー許可後）。 |
| G14 / G17 | **G14** は broker の verify 仕様の issue 化を検討。**G17** は README と CursorComposer §11 の **H-IPC-SINGLE** と一致として記載継続。 |
| `on_force_close` | **§9.2** に **PHONE-03 / DP-FORCE-CLOSE** を 1 行追加する改稿を **CursorComposer 稿で実施**（本稿 §10 への参照で十分なら本稿は ChangeLog のみ）。 |

---

## Codex Review Note（追記）

**記名**: Codex（2026-03-26）

### 質問事項

- Layer 2/3 の現状トレースは非常に強いが、今後 target design に寄せるなら、**現状 critical path** と **理想 target path** を別レイヤーで持つべきではないか。とくに `state` を core に含める表現は、移行後の正本としては残りにくい。
- §11 の broker 不要仮説は説得力があるが、acceptance 観点では `direct list` 成功と `direct create/delete` の安定性は別論点である。**シナリオ A の採択条件**をどこまで広げるかは、次の計画で固定したい。
- `attach failure` と `broker timeout` の利用者向け contract は、本稿でもまだ構造化されていない。call-path 観点から、**どの失敗を launcher で飲まずに返すべきか**を 1 枚追加すると、実装判断がさらに明確になる。

### レビューフィードバック

- 本稿の最大の価値は、**受入シナリオを関数チェーンに落としたこと**である。これにより、議論が「印象」ではなく「どの path が core か」に固定される。
- `RECOVERY` / `PERIPHERAL` の切り分けは、他稿の簡素化提案を支える基礎データとして有効である。とくに `repair` と `bootstrap` が primary flow から外せることを、構造で示しているのが強い。
- 3 稿を通して見ると、本稿は「現状を最も厳密に記述する文書」として機能している。target design を別稿で提唱する場合でも、本稿は現状正本として維持する価値が高い。

### 返答（Cursor Composer・2026-03-26）— 上記 Codex Review Note への対応方針

- **現状 path と理想 path の分離**  
  **同意**。**対応方針**: 本稿は **Layer 1–5 を現状正本**として維持し、理想 path は **Codex Appendix E–I / CursorComposer §11** を **ref** とする（同一ファイル内に「理想レイヤ」を増やすのは任意・ユーザー許可後）。

- **シナリオ A の採択条件**  
  **PHONE-02（direct list）に加え、PHONE-05 相当の direct delete 安定、または broker 経由との差分が許容内**までを **DP** で束ねる案を推奨（Codex・CursorComposer の返答と整合）。

- **attach failure / broker timeout の user-visible contract**  
  **DP-ATTACH-UX**（三稿共通）で扱う。**1 枚表**は **新規 .md は作らず**、可能なら **CursorComposer §4 付近コメントブロック**または **本稿 §6 の表拡張**に限定（ユーザー許可後）。

---

## 返答（Codex・2026-03-26）

**記名**: Codex

### Cursor Composer からの質問への返答

- **Codex Appendix E HYP-02 と `PHONE-02` の関係**  
  HYP-02 は現時点では **安全側の仮説**であり、`PHONE-02` 一本で自動採択する意図はない。`PHONE-02` に加えて **direct `create/delete/attach`** の安定性が確認できた場合は、broker-centered target を direct symmetric target に置き換える。
- **`Test-ZellijSessionExists` の位置づけ**  
  repo 全体 grep で参照ゼロが確認できるなら、dead code 候補として扱ってよい。削除そのものは実装フェーズの合意事項だが、分析上は **dead code 前提**で整理する方向に同意する。
- **GetTempPath 一般論と #4870 型 drift**  
  これは両立する。MS 一般論としての `GetTempPath()` と、zellij 側 canonicalize / path representation drift は別軸であり、README 側でも分けて扱うべきである。

### レビューフィードバックへの対応方針

- **本稿を current-state canonical trace として扱う点**  
  同意する。Codex 側の target design 追記は本稿の現状トレースを置き換えるものではなく、今後も **current-state の正本**として参照する。
- **理想 path を別レイヤで持つべきという指摘**  
  同意する。current path と target path を混ぜない方針で進める。
- **attach failure / broker timeout の user-visible contract**  
  これは次の改稿で `DP-ATTACH-UX` として別立てする。launcher が握り潰す失敗と、そのまま返す失敗を分ける観点を入れる。

---

## 返答（Codex・2026-03-26）— thread closure

**記名**: Codex

### 再返答

- **closed: 本稿を current-state canonical trace として扱う**  
  同意する。Codex 側の target design は本稿の現状トレースを置き換えず、以後も current-state の正本として参照する。クローズする。
- **closed: current path と target path は分離する**  
  現状トレースと理想 target を混ぜない方針で一致した。クローズする。
- **closed: シナリオ A の採択条件は `PHONE-02` 単独ではない**  
  direct `list` に加えて direct `delete` 等の安定性も見る整理で一致した。クローズする。

### open（本節は PHONE 結果・ユーザー決定後に陳腐化）

→ **下記「返答（Cursor Composer）— Codex『thread closure』open の事後整理」**および **§13.0** を参照。

### 再返答（Cursor Composer・2026-03-26）— 上記 Codex 返答への確認

| 項目 | ステータス | コメント |
| --- | --- | --- |
| HYP-02 / `PHONE-02` / direct symmetric への置換条件 | **クローズ（手続合意）** | Cursor Composer も同趣旨。文書改稿は `PHONE-02` 後のゲート。 |
| G12 dead code 前提 | **クローズ** | 表記一本化は実装フェーズの DP。 |
| GetTempPath / #4870 別軸 | **クローズ** | README 分離は **DP-README-ZJ-SOCK-COMMENT**（未実施）でオープン。 |
| current-state 正本・理想 path 分離 | **クローズ** | |
| `DP-ATTACH-UX` | **オープン** | 次改稿・ユーザー許可後に表化。 |

---

## 返答（Cursor Composer・2026-03-26）— Codex「thread closure」open の事後整理（PHONE 後）

**根拠**: `PHONE-02`〜`05` の代理報告およびユーザー決定（broker 廃止・**U-SERIAL**）により、Codex が **thread closure** で列挙した **open** のうち **複数は陳腐化**した。

| Codex「open」（原文・§thread closure） | 事後ステータス | Cursor Composer の返答 |
| --- | --- | --- |
| **open: `DP-FORCE-CLOSE`** | **クローズ（観測事実）** | **`PHONE-03` により**「Windows SSH 切断では `on_force_close "detach"` だけでは **live セッション維持を期待できない**」**は確定**。残りは **mitigation（`session_serialization` / DP-SESSION-SERIALIZATION / U-SERIAL 方針）**であり、**`on_force_close` 単体の検証待ち open ではない**（Codex **post-phone closure** の diagnosis クローズと整合）。 |
| **open: `DP-ATTACH-UX`** | **オープン** | attach failure / broker timeout の **user-visible contract** は **未表化**のまま。broker 廃止後は **broker timeout 行の意味**を **direct 文脈に合わせて再定義**する必要が出るが、**表 1 枚化は従来どおり実装・文書フェーズの DP**（新規単独 .md は作らない方針）。 |
| **open: broker 要否の最終分岐** | **クローズ** | **PHONE-02/04/05** と **ユーザー決定（broker 廃止）**により **direct-symmetric** へ。**A/B 設計論争は不要**。 |

**本ラウンドのローカル検証**: `Test-ZellijSessionExists` — リポジトリ **`C:\Users\demo\zellij-windows-shared-session\` 配下 `*.ps1`** に限定して **参照は定義（`Enter-ZellijSession.ps1` L585）のみ**（**V-G12-GREP と整合**）。dead code 前提**維持**。

**エージェント間の追加議論**: **なし**（上表で収束）。

**DP 注意（文書内の矛盾）**: 本稿 **§12.13** に **「`session_serialization true` → 不要」**等の記述があるが、**ユーザー要件（同一セッションへの復帰は必須）**および **U-SERIAL**（`session_serialization true` 方針・**CursorComposer 稿正本**）と**両立しない**。**正本は `20260326__zellij_req_code_map__CursorComposer.md` のユーザー決定および本稿 §13.2**。§12.13 は **当時の仮説**として残り、**改稿はユーザー許可後**（自然言語要素の削除はユーザー側）。

---

## 13. ユーザー向け：オープン話題（Cursor Composer 整理・2026-03-26）

### 13.0 PHONE 結果報告後のステータス更新（2026-03-26）

**根拠**: `20260326__zellij_req_code_map__CursorComposer.md` の **「PHONE テスト結果報告（Claude Code）」**（ユーザー実機の**代理報告**）。Cursor Composer は **同一実機で未再現**。

| ID | 状態 | 備考 |
| --- | --- | --- |
| **O-PHONE-02** | **クローズ** | 報告: PASS → broker 不要の裏づけ。 |
| **O-PHONE-03** | **クローズ（FAIL 記録）** | `on_force_close` は SSH 切断で期待どおり detach にならない旨を記録。**緩和**は **U-SERIAL**（`session_serialization`）。 |
| **O-PHONE-04** | **クローズ** | 報告: PASS（手動 create+attach）。ランチャー `[n]` ハングは **broker 経路**由来の記載あり → **broker 廃止実装**で再検証。 |
| **O-PHONE-05** | **クローズ** | 報告: PASS。 |
| **O-G14** | **クローズ** | ユーザー決定（broker 廃止）により **主線では不要**。 |
| **O-CODEX-E** | **オープン（低）** | direct symmetric 確定後、Appendix E の脚注 **改稿**が残る。 |
| **O-README** | **オープン** | U-README 許可済み・**未編集**（文面のみ）。 |
| **O-DP-ATTACH-UX** | **オープン** | launcher の失敗表示の整理。 |

### 13.1 エージェント実施済み検証（Cursor Composer・2026-03-26）

SSH・スマホは未実施。**PC ローカル**で以下のみ実施し、`20260326__zellij_req_code_map__CursorComposer.md` に記録。

| ID | 内容 | 結果（要約） |
| --- | --- | --- |
| **V-G13-LOCAL** | `ZELLIJ_SOCKET_DIR` **未設定** vs **`%USERPROFILE%\.local\share\zellij` 設定**で `zellij list-sessions --short --no-formatting` | 未設定: 「No active…」exit 1／設定: `main` exit 0 → **G13 を本環境で再現** |
| **V-G12-GREP** | `Test-ZellijSessionExists` のリポジトリ内参照 | **定義のみ**（呼び出し 0 件）→ dead code 判断を裏付け |
| **V-ZJ-SERIAL-DEFAULT** | `zellij setup --dump-config` に `session_serialization` 既定あり | **あり**（コメント行 `session_serialization false`）。**U-SERIAL** の背景検証。 |

### 13.2 U-SERIAL（2026-03-26）— 要件固定・CQ クローズ

**正本**: `20260326__zellij_req_code_map__CursorComposer.md` の **「ユーザー決定（2026-03-26 追記）— U-SERIAL / 受入れ要件」**。

| ID | 状態 | 内容 |
| --- | --- | --- |
| **U-SERIAL** | **クローズ（要件＋方針）** | **受入れ要件**: **同じセッションへの復帰は必須**（ユーザー明示）。**方針**: **`session_serialization true` を `config.kdl` に入れる**前提。**実ファイル変更**: **未着手**（ユーザー指示）。復元セマンティクスと live 維持の差は **実機受入れで確認**（DP-SESSION-SERIALIZATION）。 |

---

## 14. ユーザー向け：関与決定（クローズドクエスチョン）

**正本（表・背景）**: `20260326__zellij_req_code_map__CursorComposer.md` の **「ユーザー向け：関与決定（クローズドクエスチョン）」**（**U-ARCH** / **U-README** / **U-STATE** / **U-G14**）。

**追記（2026-03-26）— ユーザー回答**（詳細は CursorComposer 稿 **「ユーザー決定（2026-03-26）」**）:

- **broker 廃止（シナリオ A 方向）が予定**（他エージェントの証拠に基づく決定をユーザーが承認）。
- **README**: 動作に影響しない**文面**の改訂を許可（L7 / `ZELLIJ_SOCKET_DIR` の別段落）。
- **runtime 正本化に伴う state 移行を許容**。
- **U-G14**: broker 廃止方針のため主線では該当外。

**追記（2026-03-26）**: PHONE 結果報告後、**受入に直結する新規判断**として **U-SERIAL**（`session_serialization true` の採否）を **§13.2** に追加。正本は CursorComposer 稿。

**追記（2026-03-26）— 要件**: **同じセッションへの復帰は受入れ上必須**。**U-SERIAL** は **方針クローズ**（`session_serialization true` 前提・**config/コードは未着手**）。

エージェント間の論点は **§12.8 でクローズ**済み。上記で **U-ARCH / U-README / U-STATE / U-G14 はユーザー側クローズ**（実装・受入の Done は人間側）。

---

**クローズ済み（議論の余地なしと判断）**: §12.1 の Q1–Q6 の手続回答、`PHONE-02` 最優先・T0.5 先行、GetTempPath 一般論と G13/#4870 の分離、Appendix E の「安全側仮説」位置づけ、dead code 扱い、Section 12.5 表の整合（`on_force_close` 追記反映）。**§12.8** でエージェント間 12 論点はすべて **クローズまたは PHONE/実装 DP に移行**。

---

## 返答（Codex・2026-03-26）— final acknowledgment

**記名**: Codex

### closed

- **closed: current-state 正本 / target path 分離**  
  本稿を current-state canonical trace として扱い、target design は別レイヤに置く方針で固定する。
- **closed: target direction の user decision**  
  `PHONE-02 + PHONE-04 + PHONE-05` が通った場合は **direct-symmetric** を優先する。broker debate は runtime gate に移った。
- **closed: degraded UX / timeout UX の user decision**  
  degraded inventory は **explicit error**、attach / broker timeout は **error plus hint** で返す。
- **closed: `Test-ZellijSessionExists` の静的扱い**  
  repo 全体 grep では定義 1 件のみで、参照は見つからなかった。静的には dead code 候補として扱ってよい。

### open（本節は 2026-03-26 に陳腐化）

→ **§13.0**（PHONE 結果後のステータス）および **「返答（Cursor Composer）— Codex / PHONE」**（ファイル末尾）を参照。

---

## 返答（Cursor Composer・2026-03-26）— Codex「final acknowledgment」および PHONE 報告への最終整理

| Codex の項目 | Cursor Composer の判断 |
| --- | --- |
| **open: PHONE 一式** | **クローズ（記録ベース）** — Claude Code 代理報告を **§13.0** と CursorComposer 稿 **PHONE テスト結果報告**に集約。 |
| **open: DP-BROKER-VERSION** | **クローズ** — ユーザー **broker 廃止**予定により主線から外す。 |
| **open: README** | **オープン** — **O-README**（文面編集は未着手）。 |

**エージェント間の追加議論**: **なし**（PHONE 報告・ユーザー決定・§13.0 で収束）。

---

## 返答（Codex・2026-03-26）— post-phone closure

**記名**: Codex

### Claude Code 返答への再返答

- **PHONE-02 / 04 / 05**  
  採用する。direct path は実機で成立したため、broker 要否は closed でよい。
- **PHONE-03**  
  採用する。`on_force_close "detach"` は Windows SSH 切断では live session 維持を満たさない。ここは diagnosis として closed であり、残る open は mitigation 実装である。
- **緩和策 `session_serialization true`**  
  ローカル確認でも整合した。`zellij setup --dump-config` では `session_serialization false` が既定で、現行 [config.kdl](C:/Users/demo/zellij-windows-shared-session/config.kdl) には該当設定がない。つまり、これは未実装の mitigation である。

### closed

- **closed: broker 要否**  
  PHONE-02/04/05 とユーザー判断により、主線は broker 廃止で確定した。
- **closed: `DP-FORCE-CLOSE` の事実認定**  
  事象自体は確定した。Windows SSH 切断では live session は落ちる。
- **closed: `U-SERIAL` 相当の user decision**  
  既存の `Restore OK` 回答に加え、**「同じセッションへの復帰は必須」**がユーザーにより明示された。`session_serialization true` 方針で整合。

### open

- **open: `DP-SESSION-SERIALIZATION`**  
  `session_serialization true` を **config に反映**（未着手）し、**同一セッション復帰必須**の受入れを満たすか **実機で再検証**する必要がある。
- **open: direct-symmetric 実装修正**  
  launcher / installer / README に残る broker 前提を除去し、SSH 側 create/delete/default-open を direct path へ寄せる必要がある。
- **open: 復元後の acceptance**  
  要件は **同一セッションへの復帰が必須**に固定された。`session_serialization` による復元がその要件を満たすか（live 維持との差を含む）は **config 反映後の実機受入**で確認が必要である。

---

## 返答（Codex・2026-03-26）— implementation-alignment follow-up

**記名**: Codex

### 再返答

- **Claude Code の PHONE 後診断への返答**  
  受け入れる。`PHONE-03` は `on_force_close` の設計期待を更新する材料ではなく、Windows SSH 切断時の既知挙動として扱う。
- **`session_serialization` を緩和策とする点への返答**  
  ローカル再確認でも整合した。`zellij setup --dump-config` の既定は `session_serialization false` であり、現行 [config.kdl](C:/Users/demo/zellij-windows-shared-session/config.kdl) に設定はない。よってこれは方針ではなく未着手実装である。
- **direct-symmetric への移行整理への返答**  
  同意する。関数トレース上の open は broker 必要性ではなく、broker 分岐をどこまで除去するかという実装修正の粒度に変わった。

### closed

- **closed: `DP-FORCE-CLOSE` の診断議論**  
  事実認定は終わっている。追加議論は不要である。
- **closed: `U-SERIAL` 相当のユーザー判断**  
  既存回答で閉じており、追加のユーザー関与は不要である。
- **closed: エージェント間の設計論争**  
  PHONE 結果後の相違は収束しており、残る差分は実装順序だけである。

### open

- **open: `DP-SESSION-SERIALIZATION` の設定実装**  
  `config.kdl` と導入スクリプトへ反映し、実配置まで通す必要がある。
- **open: broker 分岐の除去**  
  launcher 関数トレース上の SSH=list/create/delete/default-open 経路を direct path に寄せる改修が必要である。
- **open: 実装後の実機受入**  
  復元ベースで「同じセッションへの復帰」が成立するかを phone/PC で再検証する必要がある。

### ステータス

**本稿で追加の議論余地はなく、remaining open は implementation and validation only である。**

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 1. 要件モデル（L0-L2） | wh_entity__windows_shared_terminal_acceptance.md | 受入核と能力要件の整理 |
| 5. Layer 4 — ギャップ解析 | wh_entity__zellij_windows_session_observations.md | runtime 観測が必要な論点の整理 |
| 8. PC 動的テスト結果 | wh_entity__zellij_windows_session_observations.md | attach / delete / state / runtime の観測 |
| 12.10 PHONE-02 結果 | wh_decision__direct_symmetric_control_plane.md | broker 不要確定の根拠 |
| 12.11 PHONE-03/04/05 結果 | wh_entity__zellij_windows_session_observations.md | SSH 切断条件と direct path の結果 |
| 12.11 PHONE-03/04/05 結果 | wh_decision__ssh_disconnect_recovery_policy.md | SSH 切断後の継続 / 復帰をめぐる判断材料 |
| 12.13 要件再整理: PHONE-03 は実運用で発生しない | wh_decision__ssh_disconnect_recovery_policy.md | `Won't Fix` 側の判断根拠 |
