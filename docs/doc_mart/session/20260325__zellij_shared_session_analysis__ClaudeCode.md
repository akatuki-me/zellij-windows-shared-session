# Zellij PC/スマホ共有セッション：静的解析・動的テスト・公式調査・理想設計（ClaudeCode）

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| agent | ClaudeCode |
| op_id | op_20260326__zellij_shared_session_analysis_claudecode |
| traceability | repo (`zellij-windows-shared-session/`) + 実行ログ |
| purpose | コードベースの独立分析。CursorComposerの分析との差分・動的テスト・公式ドキュメント調査・理想設計を記録 |
| parallel_gate | **merged_20260326**（3エージェント統合完了） |
| final_state | Phase F 完了（実装待ち） |
| ref | `20260325__zellij_shared_session_analysis__CursorComposer.md` |

---

## Phase A — 静的解析（CursorComposerとの差分に集中）

### S1: 未コミット差分の詳細分析

ブランチ `fix/attach-timeout-watchdog` の未コミット変更（+52/-86行）は、CPU デルタ watchdog を**probe方式**に置換する。

**削除された機構**:
- `$script:AttachWatchdogCpuThresholdMs` と CPU デルタ計測ループ
- `TotalProcessorTime` を 2 秒窓で比較する半死検出

**追加された機構**:
- SSH 早期リターン（`Invoke-ZellijAttachWithWatchdog` 内 `if ($env:SSH_CONNECTION)` L836）
- probe モデル: `Start-Process -NoNewWindow` で attach 試行 → 即座に終了すれば健全、ハングすれば半死
- `$rawResult` 配列フィルタリング（L939: `& zellij attach` の stdout 混入対策）

**設計前提**: 「`Start-Process -NoNewWindow` は ConPTY を保持しない → 健全サーバーでは zellij が "Bye from Zellij!" で即座に終了する」

→ **動的テストでこの前提が覆った**（Phase C-DT5 参照）

### S2: Profile.ps1 エントリポイント分岐

| 経路 | トリガ | Enter-ZellijSession.ps1 の起動方法 |
|---|---|---|
| PC（Windows Terminal） | WT プロファイル `commandline` | `pwsh.exe -NoLogo -NoExit -File "...Enter-ZellijSession.ps1"` |
| SSH（Termius等） | `Test-ShouldAutoEnterZellij` → `$env:SSH_CONNECTION` | Profile.ps1 末尾で自動呼び出し |
| VS Code 統合ターミナル | `$Host.Name -ne 'ConsoleHost'` | **スキップ**（デバッグメッセージのみ） |
| SCP/SFTP | `[Console]::IsInputRedirected` | **スキップ** |

CursorComposerはこのエントリポイント分岐を未記述。PC 側は**WT プロファイルの `-File` 指定が前提**であり、Profile.ps1 の自動起動ガードとは独立した経路である。

### S3: `contract_version_1/` の仕組み

```
~/.local/share/zellij/contract_version_1/
├── main        → "33180"  (サーバーPID)
├── codex_20260326_a → "5496"
└── codex_20260326_b → "37556"
```

- 各ファイル = セッション名、内容 = サーバー PID
- `list-sessions` はこのディレクトリを走査し、PID が生存中のセッションを列挙する（仮、zellij ソース未確認）
- zellij `--server` フラグはこのファイルのフルパスを引数に取る: `zellij.exe --server C:\Users\demo\.local\share\zellij\contract_version_1\main`
- named pipe の実パスはこの contract パスから派生すると推定（IPC の実装詳細は R6 で調査）

### S4: `ZELLIJ_SOCKET_DIR` の決定的重要性

- コード L7-9: `$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'` をガード条件より前にセット
- コメント `#4870 対策`: `GetTempPath()` がログオンセッション間で異なる可能性を明示
- broker も同一変数をセット（L33）
- Profile.ps1 も L8 でセット

**全 3 箇所が同じ値を独立にセットしている**。もし 1 箇所でも不整合が生じると、セッション発見に失敗する。

### S5: Broker IPC race condition

broker のファイルベース IPC は単一ファイルペアを使用:
- `broker/create-request.txt`（リクエスト）
- `broker/create-response.txt`（レスポンス）

同時に 2 つの SSH セッションが broker にリクエストすると:
1. SSH-A が `create-request.txt` に `list` を書く
2. SSH-B が同ファイルに `create foo` を上書き
3. broker が `create foo` を読み、SSH-A のリクエストは消失

**影響**: 日常運用では同時 SSH 接続は稀だが、受入テスト（PC + スマホ同時操作）では顕在化しうる。

### S6: Stale `.tmp` ファイル

`~/.local/share/zellij/launcher_state.72b05191ad9e400a9b31b297c52e49a9.tmp` が残存（259 bytes, 2026-03-25 21:06:33）。`Write-LauncherStateAtomic` の `Move-Item -Force` が中断した痕跡。launcher は無視するため実害はないが、クリーンアップ機構がない。

### S7: 機能削減候補の特定

ユーザーの「不要な機能を削る可能性がある」発言に対応し、受入テストシナリオとの突合で評価:

| 機能 | 行数（概算） | 受入テストで使用？ | 削減候補の根拠 |
|---|---|---|---|
| Bootstrap migration (`Start-LauncherStateBootstrap`) | ~80行 (L495-572) | 初回のみ（初期化済みなら不要） | 新規セットアップで `Install-ZellijSharedSession.ps1` が state を初期化すれば不要 |
| Foreign session import (`Import-ForeignSessionAndAttach`) | ~20行 (L1378-1396) | 間接的に `[e]` メニューで使用 | 「常に launcher で作成」ルールなら foreign は異常扱いで十分 |
| Zombie CIM 検出（`Repair-ZellijZombies` 経路B） | ~50行 (L1791-1829) | `[r]` repair 時のみ | `Get-CimInstance Win32_Process` は権限不足で失敗しうる。emergency reset で代替可能 |
| Managed-missing recreate (`Resolve-ManagedMissingSession`) | ~35行 (L1400-1434) | `[e]` メニューの managed-missing 分岐 | emergency reset + 自動再作成で代替可能 |
| Multi-session selection in bootstrap (`Resolve-MultiSessionSelection`) | ~20行 (L456-491) | bootstrap 時のみ | bootstrap 削除なら連動して不要 |

**削減可能行数合計**: 約 200 行（全 1947 行の約 10%）

---

## Phase B — 動的観察チェックリスト

### PC 実行可能（実施済み）

| ID | 観察対象 | 結果 | 詳細は Phase C |
|---|---|---|---|
| DT-1 | `action list-clients` | **成功**: ヘッダのみ返却（0 clients） | C-DT1 |
| DT-2 | `action dump-layout` | **成功**: 完全な KDL レイアウト定義 | C-DT2 |
| DT-3 | `watch` コマンド | **ハング（3s で kill）** | C-DT3 |
| DT-4 | Broker IPC ラウンドトリップ | **成功**: 440ms、3 セッション返却 | C-DT4 |
| DT-5b | Probe（-NoNewWindow、リダイレクトなし） | **ハング**: TUI 描画 → 5s timeout | C-DT5b |
| DT-5c | Probe（-NoNewWindow、リダイレクトあり） | **ハング**: 9622 bytes 出力 → 5s timeout | C-DT5c |
| DT-6 | Named pipe 列挙 | **失敗**: .NET API で `\\.\pipe\` アクセス不可 | C-DT6 |
| DT-7 | kill/delete-session 非存在セッション | kill: exit 0 無出力 / delete: エラー "not found" | C-DT7 |
| DT-8 | ScheduledTask 状態 | **Running** | C-DT8 |

### スマホ/SSH 必須（懸案）

| ID | テスト | 理由 |
|---|---|---|
| DS-1 | SSH 直接 `list-sessions` | named pipe ACL で空結果になるか実機確認 |
| DS-2 | SSH 直接 `action query-tab-names` | ACL の影響範囲確認 |
| DS-3 | SSH 直接 `kill-session` / `delete-session` | H3 検証 |
| DS-4 | SSH → broker → `attach` の E2E | 受入テストの核心 |
| DS-5 | PC + スマホ同時 attach | `mirror_session false` の動作確認 |
| DS-6 | SSH セッション作成 → PC から入る | 逆方向テスト |

---

## Phase C — 動的テスト結果（PC 限定）

実施日時: 2026-03-26 01:00〜01:15 UTC

### 環境スナップショット

| 項目 | 値 |
|---|---|
| zellij バージョン | 0.44.0 |
| Runtime セッション | `main`, `codex_20260326_a`, `codex_20260326_b` |
| launcher_state 管理セッション | `test`, `smptest`, `PCtest`, `main` |
| zellij プロセス数 | 5（サーバー 3 + スタック 2） |
| Broker PID | 45224 (`pwsh`, `C:\Program Files\PowerShell\7\pwsh.exe`) |
| ScheduledTask | ZellijSessionBroker: Running |

### スタックプロセス発見

| PID | コマンド | 開始時刻 | 経過 | 分類 |
|---|---|---|---|---|
| 44652 | `zellij --session main action query-tab-names` | 00:03:45 | >1 時間 | **スタック action** |
| 48616 | `zellij attach --create-background codex_20260326_a` | 00:21:53 | >40 分 | **スタック create** |

**重要**: PID 44652 は `action query-tab-names` がスタックしている。これは「action コマンドは常に迅速に完了する」という前提に対する反例。action もハングしうる。

### C-DT1: `action list-clients`

```
CLIENT_ID ZELLIJ_PANE_ID RUNNING_COMMAND
```
ヘッダのみ、データ行なし = 0 クライアント接続中。**正常**（対話 attach なし）。

health check 用途: クライアント数 > 0 なら「誰かが attach 中」を検出可能。ただし session 応答性の指標にはならない。

### C-DT2: `action dump-layout`

完全な KDL レイアウト定義を返却。`Tab #1` を含む。**正常**。

health check 用途: `query-tab-names` より重いが、レイアウト破損の検出に使える。日常の health check には過剰。

### C-DT3: `watch` コマンド

3 秒でハング → kill。`watch` は対話的 IPC（TUI レンダリング）を使用する。

**結論**: `watch` は `attach` と同じ IPC チャネルを使用する。health check 代替にはならない。

### C-DT4: Broker IPC ラウンドトリップ

```
Broker responded in 440ms: OK:list:main,codex_20260326_a,codex_20260326_b
```

**正常**。broker は desktop 権限で `list-sessions` を実行し、結果を返却。

注目: broker は 3 セッション（runtime 全体）を返却。launcher_state には 4 セッション（うち 3 つが runtime に不在）。この不整合は managed-missing 状態として設計どおり。

### C-DT5b: Probe（-NoNewWindow、リダイレクトなし）

`Start-Process -NoNewWindow -PassThru` で `zellij attach main` を実行 → **5 秒でハング**。

出力に VT エスケープシーケンスが含まれ、TUI が描画された（"Zellij (main)", "Tab #1", "Ctrl + <g> UNLOCK"）。

**重大発見**: 「`Start-Process -NoNewWindow` は ConPTY を保持しない → 即座に Bye from Zellij!」という設計前提が**覆った**。健全サーバーでも probe がハングするため、健全/半死の区別が不可能。

### C-DT5c: Probe（-NoNewWindow、リダイレクトあり）

stdout/stderr をファイルリダイレクトした場合も**5 秒でハング**。出力ファイルに 9622 bytes（VT エスケープ）が蓄積。

**結論**: リダイレクトの有無に関わらず、probe 方式は健全サーバーでもハングする。**probe 方式は機能しない**。

### C-DT6: Named pipe 列挙

`[IO.Directory]::GetFiles('\\.\pipe\')` — アクセスエラー。`Get-ChildItem '\\.\pipe\'` — パス不存在エラー（日本語ロケール）。

代替として `Get-CimInstance Win32_Process` でサーバープロセスのコマンドラインを取得:
```
zellij.exe --server C:\Users\demo\.local\share\zellij\contract_version_1\main
zellij.exe --server C:\Users\demo\.local\share\zellij\contract_version_1\codex_20260326_a
zellij.exe --server C:\Users\demo\.local\share\zellij\contract_version_1\codex_20260326_b
```

**named pipe の実パスはこのコマンドからは判明しない**。zellij ソースの調査が必要（R6）。

### C-DT7: kill-session / delete-session

- `kill-session nonexistent_test_session_xyz`: exit 0、stderr なし（**サイレント成功**）
- `delete-session nonexistent_test_session_xyz --force`: stderr "Session: nonexistent_test_session_xyz not found."

**所見**: `kill-session` は非存在セッションでもエラーを返さない。冪等な設計だが、成功/失敗の区別に注意が必要。

### C-DT8: ScheduledTask

`ZellijSessionBroker`: State = Running。**正常**。

### 追加: zellij action 全サブコマンド一覧

`zellij action --help` から取得（v0.44.0）:

主要なアクション:
- `list-clients` — クライアント一覧
- `list-panes` — ペイン一覧
- `list-tabs` — タブ一覧
- `current-tab-info` — アクティブタブ情報
- `dump-layout` — レイアウトダンプ
- `dump-screen` — ビューポートダンプ
- `query-tab-names` — タブ名クエリ
- `switch-session` — セッション切替
- `save-session` — セッション状態保存
- `detach` — デタッチ
- `rename-session` — セッション名変更
- `send-keys` — キー送信

`switch-session` が存在する。detach → re-attach なしにセッション間を移動可能。ただし TUI 内からのみ有効（`--session` フラグなし）。

---

## Phase D — 公式ドキュメント調査

### D-1: Zellij GitHub Issue #4870（GetTempPath 分岐）

**出典**: [Issue #4870](https://github.com/zellij-org/zellij/issues/4870)「[windows]: unstable over opening same session over ssh and wezterm」

| コンテキスト | GetTempPath() の返り値 |
|---|---|
| RDP / Interactive | `C:\Users\YOUR_U~1\AppData\Local\Temp\`（8.3短縮名） |
| OpenSSH | `C:\Users\your_user_name\AppData\Local\Temp\`（長い名前） |

**根本原因**: Rust の `std::env::temp_dir()` が Windows でパスを正規化しない → named pipe パス不一致 → 接続がリトライループに入る。

**状態**: **未修正**（v0.44.0 時点）。回避策 = `ZELLIJ_SOCKET_DIR` 環境変数の明示設定（本コードベースで実施済み）。

### D-2: Named Pipe ACL とログオンセッション — **ACL は実はブロッカーではない**

**出典**: [Named Pipe Security (MS)](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights), [interprocess crate](https://docs.rs/interprocess/)

**重大発見**: zellij は `interprocess` crate 経由で named pipe を作成するが、`lpSecurityAttributes` に **NULL** を渡している。これにより:
- Full control: LocalSystem, Administrators, Creator Owner
- Read access: **Everyone**, Anonymous

つまり**同一ユーザーの SSH セッションは ACL 上はアクセス可能**。従来「named pipe ACL がブロッカー」とされていた問題の真因は D-1 の GetTempPath パス分岐であり、`ZELLIJ_SOCKET_DIR` 設定で回避される。

**ログオンタイプの差異**:
- Interactive (Type 2): S-1-5-4 (INTERACTIVE)
- OpenSSH (Type 8): S-1-5-2 (NETWORK) — INTERACTIVE と排他的
- **NULL DACL ではこの差異は影響しない**

**仮説（要SSH実機検証）**: `ZELLIJ_SOCKET_DIR` が全環境で一致していれば、broker なしで SSH から直接 `list-sessions`、`action`、`kill-session` が動作する可能性がある。

### D-3: PowerShell ConPTY と Start-Process

**出典**: [ConPTY API (MS)](https://learn.microsoft.com/en-us/windows/console/createpseudoconsole), [Terminal #14459](https://github.com/microsoft/terminal/issues/14459), [PowerShell #20023](https://github.com/PowerShell/PowerShell/issues/20023)

- `Start-Process -NoNewWindow`: **親コンソールを共有**。新しい ConPTY は作成されない
- 2つのプロセスが同じコンソール I/O を競合 → 画面崩壊・入力喪失
- TUI アプリは専用 pseudoconsole が必要
- **`zellij action` コマンドは TUI 不要** → 非対話コンテキストから動作する

**DT-5b/c の説明**: probe が「ハング」したのは、実際には親コンソールを共有して TUI を正常にレンダリングしていた。「ConPTY 不備で即終了」ではなく「親コンソール共有で正常動作（ただし親と競合）」が正しい。

### D-4: Zellij IPC 実装

**出典**: [zellij-utils/src/ipc.rs](https://github.com/zellij-org/zellij/blob/main/zellij-utils/src/ipc.rs), [consts.rs](https://github.com/zellij-org/zellij/blob/main/zellij-utils/src/consts.rs)

- **Windows**: `interprocess` crate の `LocalSocketStream` → `\\.\pipe\` namespace の named pipe
- **メッセージ**: Protocol Buffers（`prost` crate）
- **パス構築**: `ZELLIJ_SOCKET_DIR` → `contract_version_1/` → セッション名ファイル（PID 格納）
- **リプライパイプ**: `-reply` サフィックス
- **最大パス長**: Windows = 256 bytes

### D-5: Zellij v0.44.0 リリースノート

**出典**: [Release v0.44.0](https://github.com/zellij-org/zellij/releases/tag/v0.44.0)

- Windows support は**安定機能として提示**（experimental 表記なし）
- `zellij watch`（読み取り専用セッション接続）は v0.44.0 の新機能
- CLI Automation（`--blocking` 等）も v0.44.0
- Windows 固有の制限は**リリースノートに記載なし**（実際は issue #4870, #4745 等あり）

### D-5: 動的テストで確定した技術的事実

| 事実 | 根拠 | CursorComposer記述との差異 |
|---|---|---|
| `Start-Process -NoNewWindow` は ConPTY を**保持する**（条件依存） | DT-5b: TUI 描画 + ハング | CursorComposerは「ConPTY 不備で即座に終了」を事実として記述 |
| `action query-tab-names` もハングしうる | PID 44652: 1 時間以上スタック | CursorComposerは action の高速完了を前提 |
| `watch` は `attach` と同じ対話的 IPC を使用 | DT-3: 3s でハング | CursorComposer未調査 |
| Broker IPC ラウンドトリップ: ~440ms | DT-4 | CursorComposer未計測 |
| `kill-session` 非存在セッション: exit 0（サイレント） | DT-7 | CursorComposer未調査 |
| Probe 方式（リダイレクト有無問わず）: 健全サーバーでもハング | DT-5b, DT-5c | **probe 方式の設計前提を覆す** |

---

## Phase E — 理想設計の提唱（仮説検証付き）

### H1: `watch` が attach と同じ IPC を使用 → health check 代替にならない

**検証結果**: **確認済み**（DT-3）。`watch` は 3 秒でハング。health check には使えない。

### H2: SSH health check は broker proxy `action` でも半死検出不可

**論証**:
1. 引継ぎ文書: 「action commands respond, attach hangs」（半死状態の定義）
2. DT-5b/c: 健全サーバーでも probe がハング → probe は健全/半死を区別不能
3. PID 44652: action 自体もスタックしうる → action ベースの health check も偽陰性を生む
4. 結論: SSH 側では**いかなる非対話的 health check も attach の成否を予測できない**

**提唱**: SSH 側は health check をスキップし、attach を直接試行する。ハング時はユーザーが Ctrl+C → `[r]` repair で対処。これは現在の未コミットコードの方針と一致するが、**probe 方式は不要**（probe は機能しないため）。

### H3: `kill-session` / `delete-session` が named pipe ACL の影響を受けるか

**部分的検証**: デスクトップからは正常動作（DT-7）。SSH からの検証は DS-3 として保留。

**論理的推論**: `kill-session` と `delete-session` は `action` と同じ IPC チャネル（named pipe）を使用するはず。SSH から `action` が ACL で失敗するなら、`kill-session` / `delete-session` も失敗する可能性が高い。

→ **broker に `delete` コマンドの追加が必要**（確度: 高）

### H4: 機能削減で複雑性を大幅低減可能

**受入テストシナリオとの突合**:

| 受入テスト操作 | 必要な機能 | 不要な機能 |
|---|---|---|
| Enter で既定セッション | `Open-DefaultSession` | |
| 新規セッション作成 | `Start-ManagedCreateAndAttach` | |
| セッション切替 | `Select-ExistingSession` (managed-present) | foreign import |
| セッション削除 | `Remove-OneManagedSession` (present) | managed-missing deletion UI |
| `[b]` 通常シェル | メインループ `b` | |
| スマホから同一セッション | broker `list` + `create` + `attach` | |

**削除可能な機能**:
1. **Bootstrap migration** (~80行): `Install-ZellijSharedSession.ps1` で空 state を初期化すれば不要
2. **Foreign session import** (~20行): 「launcher 外で作ったセッション」は repair で対処可能
3. **Zombie CIM 経路B** (~50行): `Get-CimInstance` 依存。emergency reset で代替
4. **Managed-missing recreate サブメニュー** (~35行): missing は自動再作成 or repair で対処
5. **Probe 方式 watchdog** (~60行): **機能しない**ことが動的テストで判明。削除必須

**合計削除候補**: ~245行

### H5: `action list-clients` で stale サーバー検出可能

**検証結果**: `list-clients` はヘッダのみ返却（0 clients）。クライアント数はわかるが、サーバーの stale 検出には不十分。stale の判定基準（「長時間クライアント 0」）は zellij 側で管理されており、launcher から判定するには追加情報が必要。

**結論**: `list-clients` は補助情報としては有用だが、health check の主軸にはならない。

### H6: Broker IPC に race condition あり

**論証**:
1. 単一ファイルペア（create-request.txt / create-response.txt）を全 SSH セッションが共有
2. broker は 500ms ポーリングで 1 リクエストずつ処理
3. 2 つの SSH セッションが同時にリクエスト → 後発が先発を上書き

**影響範囲**: 日常運用では低確率。受入テスト（PC + スマホ同時操作）では broker 操作のタイミングが重なる可能性あり。

**改善案**:
- A: リクエストファイルに UUID を含め、レスポンスも UUID 対応にする（中規模変更）
- B: broker をTCP/WebSocket に変更する（大規模変更、過剰な可能性）
- C: 現状維持 + ドキュメントで同時操作の制約を明記（最小変更）

**提唱**: 受入テストの範囲では C で十分。将来的に A を検討。

### 総合設計提唱

#### probe 方式の廃止と代替

probe 方式は機能しないため廃止。代替:

**PC 側**: health check (`action query-tab-names`) → 成功なら直接 `& zellij attach`。action もスタックしうるが、タイムアウトで保護されているため許容範囲。attach がハングした場合は Ctrl+C → メニューに戻る。

**SSH 側**: broker 経由で `action query-tab-names` を実行（新規 `action` コマンド追加）→ 成功なら直接 `& zellij attach`。失敗/タイムアウト時はスキップして直接 attach を試行。

#### broker scope の拡張

| コマンド | 現状 | 提唱 |
|---|---|---|
| `list` | 実装済み | 維持 |
| `create <name>` | 実装済み | 維持 |
| `action <session> <args>` | **未実装** | **追加**（health check 用） |
| `delete <name>` | **未実装** | **追加**（SSH からのセッション削除） |

#### 全体構成の簡略化

```
Enter-ZellijSession.ps1 （簡略化後、推定 ~1700 行）
├── ガード条件（維持）
├── State 管理（維持、bootstrap 削除）
├── Broker 通信（維持 + action/delete 追加）
├── Health check（probe 廃止 → action のみ）
├── Attach（直接 & zellij attach、watchdog 不要）
├── メニュー（維持、foreign import 簡略化）
├── Delete（SSH: broker 経由に変更）
└── Repair（CIM 経路 B 削除、emergency reset 中心）

Start-ZellijBroker.ps1 （拡張後、推定 ~300 行）
├── list（維持）
├── create（維持）
├── action（新規: health check + 汎用 action proxy）
└── delete（新規: kill-session + delete-session 代行）
```

---

## 並行エージェント待ちゲート

### 確定している状態

| 項目 | 状態 |
|---|---|
| Phase A〜C（静的解析 + 動的テスト） | **完了** |
| Phase D（公式ドキュメント調査） | **一部完了、調査エージェント結果統合待ち** |
| Phase E（理想設計） | **草案完了** |
| Phase F（他ドキュメント統合 → 最終修正計画） | **未着手（ユーザー合図待ち）** |

### 待っているもの

1. ドキュメント調査エージェントの完了（Phase D 追記）
2. 他の並行エージェント 2 名の成果物
3. ユーザーの「並行作業完了」合図

### 再開時チェックリスト

1. Phase D の調査結果を統合
2. `doc_mart/session/` を再スキャンし、他エージェントの zellij 関連文書を列挙
3. 本文書の Phase E と他エージェントの提案を突合
4. 矛盾・重複・新規 DP を整理
5. 最終コード修正計画を最小差分で提示

---

## Phase F — 3エージェント統合・最終コード修正計画

### 参照した並行文書

| ファイル | エージェント | 主要貢献 |
|---|---|---|
| `20260325__zellij_shared_session_analysis__CursorComposer.md` | CursorComposer | Phase G で 3 文書を先行統合。broker scope 拡張計画を P0〜P3 で優先度付け |
| `20260326__zellij_shared_session_analysis__Codex.md` | Codex | PC 実機で `action query-tab-names` タイムアウト確認、`delete-session -f` exit 2 確認。health check を「常時ゲートから外す」提唱 |
| （本ファイル Phase A〜E） | ClaudeCode | probe 方式破綻の実証、Broker IPC race condition 指摘、ACL は真のブロッカーでないことを調査で判明 |

### 3エージェント間で合意した論点

| 論点 | 合意内容 | 根拠 |
|---|---|---|
| **probe 方式廃止** | `Invoke-ZellijAttachWithWatchdog` の probe フェーズを削除 | ClaudeCode DT-5b/c + Codex C-5: 健全サーバーでもハング |
| **health check 緩和** | `Test-ZellijSessionResponsive` を attach のブロッキングゲートから**警告のみ**に降格、またはオプション化 | Codex C-3: action がタイムアウト、ClaudeCode PID 44652: action スタック |
| **broker scope 拡張** | `delete` を broker 化（SSH 対称性の確保） | CursorComposer Phase F, Codex E-2, ClaudeCode H3 |
| **broker `action` proxy** | health check 用に `action` コマンドを broker に追加（優先度は delete より低い） | CursorComposer Phase F, ClaudeCode H2 |
| **IPC race condition** | 単一 req/res ファイルの競合リスク認識。最小対応はドキュメント記載 | ClaudeCode S5/H6, Codex DP-FILE-IPC |

### 衝突した実測と統合結論

| 項目 | CursorComposer Phase C | ClaudeCode / Codex | 統合結論 |
|---|---|---|---|
| `action query-tab-names` | 即時成功 (`Tab #1`) | タイムアウト / スタック | **runtime 状態依存**。スタックプロセス残留時は新規 action もハングしうる |
| ConPTY + `-NoNewWindow` | 「ConPTY 不備で即終了」 | TUI 描画 + ハング | 「親コンソール共有で正常動作」が正しい（D-3 で解明） |

### **新発見: ACL ではなく GetTempPath が真のブロッカー**

調査エージェントの結果（D-2）により、従来「named pipe ACL」と信じられていた SSH ブロッカーの真因は **GetTempPath() のパス分岐（8.3 短縮名 vs 長い名前）** であることが判明。`ZELLIJ_SOCKET_DIR` を全環境で統一セットすることで回避済み。

**影響**: broker の存在意義を再評価する必要がある。`ZELLIJ_SOCKET_DIR` が正しくセットされていれば、SSH から直接 `list-sessions`、`action`、`kill-session` が動作する可能性がある。ただし**未検証**（DS-1〜DS-3）。

### 最終コード修正計画

#### 前提DP（修正計画の分岐点）

| DP | 質問 | 隔離策 |
|---|---|---|
| DP-BROKER-NEED | `ZELLIJ_SOCKET_DIR` 統一下で SSH から直接 zellij CLI が動作するか？ | SSH 実機テストで検証。動作すれば broker は list/create/delete に不要化し、大幅簡略化が可能 |
| DP-HEALTH-GATE | health check を attach 前ゲートにするか、警告のみにするか？ | 警告のみをデフォルトとし、DP として残す |

#### P0 — 最小修正（SSH 対称性の確保）

**対象**: `Start-ZellijBroker.ps1`, `Enter-ZellijSession.ps1`

1. **broker に `delete` コマンド追加**
   - `Start-ZellijBroker.ps1`: `Invoke-BrokerDelete` 関数（`kill-session` + `delete-session --force`）
   - 応答: `OK:delete:<name>` / `ERROR:<message>`

2. **launcher の SSH delete を broker 経由に変更**
   - `Enter-ZellijSession.ps1`: `Remove-OneManagedSession` 内 `$env:SSH_CONNECTION` 分岐追加
   - `Request-BrokerDeleteSession` 関数新規（`Send-BrokerRequest -Command "delete $Name"`）

3. **probe フェーズ削除**
   - `Invoke-ZellijAttachWithWatchdog` を簡略化: probe 部分を削除し、直接 `& zellij attach` に
   - SSH パス（既存の `if ($env:SSH_CONNECTION)` 分岐）はそのまま

4. **health check 緩和**
   - `Attach-ZellijSession` 内: `Test-ZellijSessionResponsive` がタイムアウト/エラー時、**attach を中止せず警告のみ**に変更
   - 緊急復旧の自動トリガーはそのまま（ユーザー確認付き）

#### P1 — broker `action` proxy（オプション）

5. **broker に `action` コマンド追加**
   - `Start-ZellijBroker.ps1`: `Invoke-BrokerAction` 関数
   - 応答: `OK:action:<stdout>` / `ERROR:<message>`

6. **launcher の SSH health を broker 経由に変更**
   - `Test-ZellijSessionResponsive` 内 `$env:SSH_CONNECTION` 分岐追加
   - `Request-BrokerAction` 関数新規

#### P2 — IPC 信頼性

7. **request-id 付き IPC**（任意、最小変更は README 記載のみ）
   - `create-request.<uuid>.txt` → `create-response.<uuid>.txt`
   - broker: glob で `create-request.*.txt` をポーリング
   - launcher: UUID 生成 → 自分の応答のみ読み取り

#### P3 — 機能削減（別コミット）

8. **削除候補**（受入テスト影響なし）:
   - Bootstrap migration (~80行): `Install-ZellijSharedSession.ps1` で空 state 初期化に変更
   - Foreign session import 確認ダイアログ (~20行): 自動取り込み or repair 統合
   - Zombie CIM 経路B (~50行): emergency reset で代替
   - Managed-missing recreate サブメニュー (~35行): 自動再作成に統合

#### P4 — SSH 実機検証後の判断

9. **DP-BROKER-NEED の検証**
   - SSH から直接 `zellij list-sessions --short --no-formatting` 実行
   - SSH から直接 `zellij --session main action query-tab-names` 実行
   - SSH から直接 `zellij kill-session <name>` 実行
   - **全て成功すれば**: broker は「SSH 環境で ZELLIJ_SOCKET_DIR 未セットの保険」に格下げ可能。launcher の SSH 分岐を broker 必須から broker フォールバックに変更
   - **一部失敗すれば**: broker は SSH の必須インフラとして P0 の方針を維持

### 変更対象ファイル

| ファイル | P0 | P1 | P2 | P3 |
|---|---|---|---|---|
| `Start-ZellijBroker.ps1` | `delete` 追加 | `action` 追加 | request-id | — |
| `Enter-ZellijSession.ps1` | SSH delete broker化, probe削除, health緩和 | SSH health broker化 | — | 機能削減 |
| `README.md` | プロトコル更新 | — | 同時操作制約記載 | — |
| `Install-ZellijSharedSession.ps1` | — | — | — | 空state初期化 |

### 受入テスト計画（P0 実装後）

| テスト | PC | スマホ |
|---|---|---|
| Enter で既定セッション | ターミナル起動→Enter→main | SSH接続→Enter→main（PCと同一セッション） |
| 新規セッション作成 | [n]→名前入力→テスト文字列 | 同上 |
| 作成セッション確認 | — | スマホから入り文字列確認 |
| セッション切替 | [e]→選択 | 同上 |
| セッション削除 | [d]→選択→消失確認 | 同上 |
| [b] 通常シェル | [b]→PowerShell | 同上 |
| **逆方向**（PC↔スマホ入替） | スマホ作成をPCから確認 | スマホ起点で全操作 |

---

## ChangeLog

| 日付 | 変更 |
|---|---|
| 2026-03-26 | 初版: Phase A〜E を作成。動的テスト DT-1〜DT-8 を実施。probe 方式破綻を発見。 |
| 2026-03-26 | Phase D 調査結果統合（R1-R6）。ACL ではなく GetTempPath が真のブロッカーであることを判明。 |
| 2026-03-26 | Phase F: 3 エージェント統合。最終コード修正計画 P0〜P4 を策定。DP-BROKER-NEED を新設。 |

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| Phase C — 動的テスト結果（PC 限定） | （未還元） | 後続の `20260326__zellij_req_func_trace__ClaudeCode.md` と `20260326__zellij_req_code_map__CursorComposer.md` に包含 |
| Phase D — 公式ドキュメント調査 | （未還元） | 後続の統合文書に包含 |
| Phase E — 理想設計の提唱（仮説検証付き） | （未還元） | 後続の統合文書に包含 |
