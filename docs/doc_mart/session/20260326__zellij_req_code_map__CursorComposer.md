# Zellij 共有ターミナル：要件階層・コード対応（静的解析 + PC 動的検証）

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| agent | CursorComposer |
| op_id | op_20260326__zellij_req_code_map__CursorComposer |
| traceability | repo: `C:\Users\demo\worktrees\zellij-shared-session__cursor-agent` → **commit `8edee05a1fe9a40866f867f638630cb02a9e7561`**（メイン clone 同 SHA なら同一内容）。PC 動的検証実施: **2026-03-26**（同一 commit 上の `Start-ZellijBroker.ps1` で broker 再起動後に IPC 実施）。 |
| purpose | ユーザー受入シナリオ（PC/スマホ双方向）を階層要件として固定し、現行コードへの静的マッピング・批判的レビュー・動的検証スコープアウトを記録する。**追記**: PC 限定で broker ファイル IPC と Zellij CLI 一覧を実施し、スマホ経路は懸案として §9 に分離した。**§11**: 調査・動的検証に基づく理想設計の提唱と現状対比（仮説・DP のみ。Done 宣言は人間側）。**ユーザー決定（2026-03-26）**: 他エージェントの証拠に基づき **broker 廃止（シナリオ A 方向）が予定**。**runtime 正本化に伴う state 移行を許容**。README は **動作に影響しない文面改訂を許可**。**要件（2026-03-26 追記）**: **同じセッションへの復帰は受入れ上必須** → **`session_serialization true` を config に入れる方針**（**コード・config の実変更は未着手**）。 |
| parallel_gate | 静的解析 + **PC 上 broker IPC（list/create/delete）および CLI list は実施済み（過去ベースライン）**。**設計上の進行方向は broker 廃止・direct 対称（ユーザー決定・2026-03-26）**。**スマホ**（Termius・SSH attach・受入 §1.1 手順 2,4,6,8 および §1.2 全体）は未検証（§9）。 |
| final_state | **user_decision_broker_deprecate_runtime_truth_migration_ok**（実装・受入の Done 宣言は人間側。§9 懸案・実機 PHONE 系は残りうる） |
| ref_wh | なし |
| artifacts | `Enter-ZellijSession.ps1`, `Start-ZellijBroker.ps1`, `Install-ZellijSharedSession.ps1`, `Register-ZellijBrokerTask.ps1`, `config.kdl`, `README.md`, `%USERPROFILE%\.local\share\zellij\launcher_state.json`, `broker\create-request.txt` / `create-response.txt` |

---

## 1. 要求モデル（階層）

| レベル | 内容 |
| --- | --- |
| **L0** | **PC のターミナルをスマホからも使用する**（共有 Zellij セッション経由）。 |
| **L1** | セッションは **PC 側・スマホ（SSH）側の両方から作成可能**であること。作成したセッションおよび既定セッションに **双方から attach（同時利用）** できること。 |
| **L2** | 下記 **受入シナリオ**でユーザーが成功と判断すること（本稿のトレーサビリティの錨）。 |

### 1.1 受入シナリオ：PC メインテスト

| 手順 | 操作者 | 操作（概要） |
| --- | --- | --- |
| 1 | PC | ターミナル起動 → **Enter** で既定セッションを開く → テスト用入力 |
| 2 | スマホ | ターミナル起動 → **Enter** → 既定セッションに入り、**同一セッション接続**を確認 |
| 3 | PC | **新しいセッション作成**（メニュー `[n]`）→ テスト用入力 |
| 4 | スマホ | **作成したセッションに入り**、接続を確認 |
| 5 | PC | **既存セッションから**、作成したセッションへ入る（メニュー `[e]`） |
| 6 | スマホ | **既存セッションから** PC で作成したセッションへ入る |
| 7 | PC | **作成したセッションを削除**（メニュー `[d]`） |
| 8 | スマホ | **既存セッション一覧からの消失**を確認 |
| 9 | PC・スマホ | **`[b]`** で通常の PowerShell に入る（バイパス） |

### 1.2 受入シナリオ：スマホ メインテスト

上表の **PC とスマホの役割を逆転**した同一論点（起動・既定・新規・切替・削除・`b`）を満たすこと。

---

## 2. 実装アーキテクチャ（構造）

### 2.1 コンポーネント関係（静的）

```mermaid
flowchart TB
  subgraph launcher [Enter-ZellijSession.ps1]
    Menu[メニュー Enter_e_n_d_r_b]
    StateRW[launcher_state.json R/W]
    Inv[Get-RuntimeSessionNames 等]
  end
  subgraph runtime [Zellij runtime]
    ZJ[zellij.exe]
    Sock[ZELLIJ_SOCKET_DIR]
  end
  subgraph broker [Start-ZellijBroker.ps1 デスクトップ常駐]
    IPC[create-request.txt / create-response.txt]
    BCmd[list_create_delete]
  end
  Menu --> StateRW
  Menu --> Inv
  Inv -->|"PC: 直接 list"| ZJ
  Inv -->|"SSH: Send-BrokerRequest list"| IPC
  BCmd --> ZJ
  IPC --> BCmd
  Sock --- ZJ
```

### 2.2 責務対応表（主要関数・経路）

| 関心事 | PC（`SSH_CONNECTION` なし） | SSH（`SSH_CONNECTION` あり） |
| --- | --- | --- |
| **runtime 一覧** | `Get-RuntimeSessionNames` → `Invoke-ZellijWithTimeout` + `list-sessions` | 同関数内で `Request-BrokerListSessions` → broker `list` |
| **セッション作成** | `Start-ZellijRuntimeCreate` → `attach --create-background` | `Request-BrokerCreateSession` → broker `create` |
| **attach** | `Attach-ZellijSession` → `Invoke-ZellijAttachWithWatchdog` → `zellij attach` | 同じ（broker 非経由） |
| **削除（managed）** | `Remove-OneManagedSession` → `Invoke-ZellijControlCommand`（kill + delete） | `Request-BrokerDeleteSession` → broker `delete` + launcher 側 verify |
| **state 正本** | `launcher_state.json`（`Read/Write-LauncherState*`、`Add/Remove-ManagedSessionRecord`） | 同じファイル（パスはユーザープロファイル配下） |
| **repair / emergency** | `Repair-ZellijZombies`, `Invoke-ZellijEmergencyReset` 等 | 同じスクリプト |

**根拠ファイル**: `Enter-ZellijSession.ps1`（`Get-RuntimeSessionNames` 153 行付近、`Start-ZellijRuntimeCreate` 996–1038、`Remove-OneManagedSession` 1452–1458）、`Start-ZellijBroker.ps1`（`list` / `create` / `delete` の switch 253–257 行付近）。

---

## 3. 受入シナリオ → コード対応（トレーサビリティ）

| 受入手順（要約） | メニュー / 環境 | 主な実装 | broker 利用 |
| --- | --- | --- | --- |
| 既定セッションを Enter で開く | `[Enter]` 空入力 | `Open-DefaultSession`（`ZELLIJ_DEFAULT_SESSION`、既定 `main`）→ `Attach-ZellijSession` または `Start-ManagedCreateAndAttach` | 一覧は SSH のみ list。attach は常に直接 |
| 新規セッション作成 | `[n]` | `New-SessionName` → `Start-ManagedCreateAndAttach` → `Start-ZellijRuntimeCreate` | SSH: create のみ |
| 別セッションへ入る | `[e]` | `Select-ExistingSession`（inventory: managed / foreign / anomaly）→ `Attach-ZellijSession` または import | 一覧は SSH で list |
| セッション削除・一覧から消失 | `[d]` | `Remove-ZellijSessions` → `Remove-OneManagedSession` | SSH: delete |
| 通常 PowerShell | `[b]` | メインループで `$script:launcherDone = $true` のみ（Zellij へ入らない） | なし |

**補足（静的）**:

- 「既存から作成したセッションへ入る」は **`[e]` の選択**で満たす設計。複数 attach の同時性は Zellij/PTY の制約（README「既知の制約」）に依存。
- 削除の「一覧」は **`[d]` が managed のみ**を列挙。ユーザーが **foreign だけ**を残したケースは `existing` で別扱いになる（README「管理外操作」）。

---

## 4. 批判的静的レビュー

| ID | 観点 | 内容 |
| --- | --- | --- |
| **CRIT-README-BROKER** | ドキュメント整合 | 現行 `README.md`（Broker プロトコル）は `list` / `create` / `delete` と **単一ファイル IPC の同時リクエスト制約**を記載しており、`Start-ZellijBroker.ps1` と整合。 |
| **CRIT-DEAD-HEALTH** | 死蔵コード | `Test-ZellijSessionResponsive`（`query-tab-names`）は **定義のみで本文から呼び出されない**（`Enter-ZellijSession.ps1` 内 grep 参照ゼロ）。attach はコメントどおり **`zellij attach` 直接**に簡素化済み。削除・整理は別判断（DP）。 |
| **CRIT-COMPLEXITY** | 過剰複雑性（対 L0） | L0 は「共有ターミナル」だが、実装は **launcher_state 正本・foreign/anomaly・repair・emergency reset** を含み運用コストが大きい。簡素化は要件合意後の DP。 |
| **CRIT-SSH-ATTACH** | 対称性リスク | **list/create/delete** は SSH で broker 経由。**attach** は SSH でも **`& zellij attach`**（broker 非仲介）。共有要件の核心は満たしうるが、環境・named pipe・#4870 周りの差は **静的には保証不能** → 動的へ。 |
| **CRIT-IPC-RACE** | 並行性 | README が明示する通り **単一 req/res ファイル**のため、同時 SSH からの競合で上書き可能。厳密排他は未実装。 |
| **CRIT-CREATE-PC** | PC 側 create | ローカルは `attach --create-background` を **10s タイムアウト**で実行。別セッションでハング/長時間ブロックする報告は doc_mart 他稿（Codex）にあり、**環境依存の動的論点**。 |
| **CRIT-BROKER-RESTART** | broker の陳腐化 | 長期稼働の broker が**古いスクリプト**のままだと `delete` が解釈されず `ERROR:Invalid session name` になりうる（§8.2, §8.6）。**コード更新後は broker 再起動**を推奨。 |

---

## 5. 動的観察スコープアウト（本稿では実行しない）

以下は **コード静的解析だけでは確定できない**ため、受入・回帰の際に観察対象として切り出す。

| ID | 観察対象 | 理由 |
| --- | --- | --- |
| **DYN-01** | Termius 等からの **実 attach・入力の相互反映・切断後** | PTY・ネットワーク・クライアント依存。 |
| **DYN-02** | **スマホ主導**受入（PC 主導の逆）の再現性 | 操作順・タイミング・broker 起動状態が変わる。 |
| **DYN-03** | **複数端末同時**の `list`/`create`/`delete` と IPC 競合 | 静的では再現手順の有効性のみ。 |
| **DYN-04** | Zellij 0.44 Windows における **create-background / kill / delete** の成否・終了コード | CLI 実挙動はバージョン・セッション状態依存。 |
| **DYN-05** | `Ensure-BrokerRunning` / タスク **`ZellijSessionBroker`** の失敗モード | ログオン・権限・ポリシー依存。 |
| **DYN-06** | Tailscale・SSH・デスクトップ **broker** の同時前提が切れたときの挙動 | インフラ構成依存。 |
| **DYN-07** | **`[b]` 後**のシェルと Zellij のプロセス関係 | ユーザーが「成功」とみなす範囲の確認。 |

---

## 6. 突合：`20260325__zellij_shared_session_analysis__CursorComposer.md` との差分（当時スナップショット vs 本稿ベース）

本稿の正は **commit `8edee05a1fe9a40866f867f638630cb02a9e7561`**。2025-03-25 稿は **当時のコードスナップショットに紐づく記述**として読み替える。

| 項目 | 20260325 稿（要約） | 本稿（`8edee05` 時点） |
| --- | --- | --- |
| Broker 範囲 | `list` / `create` **のみ**（`delete` 非実装と記載） | **`delete`** を broker が実装。`Request-BrokerDeleteSession` が SSH で利用。 |
| SSH 削除 | broker 非経由で ACL 問題、と記載 | **SSH は broker 経由削除**（`Remove-OneManagedSession` 1452 行付近）。 |
| attach / probe | `Start-Process` probe + SSH は probe skip 等 | **`Invoke-ZellijAttachWithWatchdog` は `zellij attach` のみ**（probe 廃止コメントあり）。 |
| `Test-ZellijSessionResponsive` | health 前提として論じられうる | **未参照の定義残存**（死蔵）。 |

---

## 7. Traceability（参照の置き場所）

| 何を | どこに |
| --- | --- |
| 要件 L0–L2・受入表 | 本ファイル §1 |
| コード対応・批判 | 本ファイル §2–4 |
| 動的検証の切り出し | 本ファイル §5 |
| PC 限定の実測結果 | 本ファイル §8 |
| スマホ側の未検証・懸案 | 本ファイル §9 |
| 公式ドキュメント調査ログ | 本ファイル §10 |
| 理想設計の提唱・現状対比・未決 DP | 本ファイル §11 |
| 実装詳細・プロトコル表 | repo `README.md`（commit 上記と一致する版） |
| 履歴別分析 | `doc_mart/session/20260325__zellij_shared_session_analysis__CursorComposer.md`, `20260326__zellij_shared_session_analysis__Codex.md` 等（内容は日付・コミットで差異あり） |

---

## 8. PC 動的検証（2026-03-26）

### 8.1 環境スナップショット

| 項目 | 結果 |
| --- | --- |
| 対象 commit | `8edee05a1fe9a40866f867f638630cb02a9e7561` |
| `zellij.exe` | `%USERPROFILE%\.local\bin\zellij.exe` 存在 |
| `zellij --version` | `zellij 0.44.0` |
| broker ディレクトリ | `%USERPROFILE%\.local\share\zellij\broker\` |

### 8.2 broker プロセスと「古い broker」事象

| 項目 | 結果 |
| --- | --- |
| 初回観測 PID | `7116`（`pwsh`、当日 05:39 起動相当） |
| 初回 heartbeat | UTC `2026-03-26T03:09:20Z` 前後（鮮度あり） |
| **初回 IPC で `delete` が失敗した理由（推定・確信度: 高）** | 実行中プロセスが **`delete` サブコマンド導入前**の `Start-ZellijBroker.ps1` で起動されていた。旧実装ではコマンド行が「list / create のみ」にマッチし、`delete foo` は **マッチに失敗**して後方互換の **create** に落ち、スペースを含む擬似セッション名となり **`ERROR:Invalid session name`** となる。 |
| 対処 | worktree 上の現行 `Start-ZellijBroker.ps1` で broker を**再起動**（新 PID **`37876`**）。以降 `delete` は README 記載どおり応答。 |

### 8.3 broker ファイル IPC（再起動後・SSH 経路と同じプロトコル）

`create-request.txt` / `create-response.txt` に UTF-8（BOM なし）で 1 行書き込み、応答ファイル出現まで最大約 30s 待機。

| 手順 | リクエスト行 | 応答（全文） | 結果 |
| --- | --- | --- | --- |
| クリーンアップ | `delete pc_dyn_b2` | `OK:delete:pc_dyn_b2` | 成功（残存していたテスト用セッションを削除） |
| 1 | `list` | `OK:list:main` | 成功 |
| 2 | `create pc_dyn_b3` | `OK:create:pc_dyn_b3` | 成功 |
| 3 | `list` | `OK:list:main,pc_dyn_b3` | 成功 |
| 4 | `delete pc_dyn_b3` | `OK:delete:pc_dyn_b3` | 成功 |
| 5 | `list` | `OK:list:main` | 成功 |

### 8.4 Zellij 直接 CLI（デスクトップ経路）

| 手順 | コマンド | 結果 |
| --- | --- | --- |
| 検証後 | `zellij list-sessions --short --no-formatting` | `main` のみ（broker `list` の最終状態と一致） |

### 8.5 スキップした項目（本ラウンド）

| 項目 | 理由 |
| --- | --- |
| `attach --create-background` の対話なし検証 | プランどおり。過去ログでハング様の挙動が報告されており、本環境で長時間ブロックさせない。 |
| 対話ランチャー `Enter-ZellijSession.ps1` のメニュー操作（Enter / e / n / d / b） | `Read-Host` ベースのためエージェントの自動化は行わず、**手動受入**とする。 |

### 8.6 運用示唆

§4 **CRIT-BROKER-RESTART** と同内容。broker を**コード更新後も古いプロセスのまま**にすると、`delete` 等の新プロトコルが無効化され、一見すると「Invalid session name」になる。**デプロイ後は broker 再起動**（またはタスク再登録・ログオン再試行）を前提にすべき。

---

## 9. スマホ側懸案（本 PC 検証では代替不能）

以下は **PC だけでは受入 §1 を完遂できない**論点として残す。実機（Tailscale + Termius + SSH）での検証と、ユーザーによる成功判断が必要。

### 9.1 受入シナリオとの対応（ギャップ）

| 受入（§1.1 / §1.2） | PC 動的検証でカバーしたか | 懸案 |
| --- | --- | --- |
| 手順 1,3,5,7,9（PC 操作中心） | **未**（ランチャー対話は手動扱い §8.5） | メニュー Enter / e / n / d / b の実操作確認はユーザー側。 |
| 手順 **2,4,6,8**（スマホ） | **否** | **attach・同一セッション認識・一覧の見え方**は SSH + Termius 依存（**DYN-01, DYN-06**）。 |
| §1.2 スマホ メインテスト全体 | **否** | **DYN-02**（操作順・主導端末の逆転）。 |
| broker `list`/`create`/`delete` の成否 | **一部**（§8.3 はデスクトップ broker のみ） | **DYN-03**（複数 SSH 同時・IPC 競合）は未再現。 |

### 9.2 次に実機で詰めるべき観察（§5 との対応）

| 本稿 ID | スマホ実機で優先する観察 |
| --- | --- |
| DYN-01 | Termius から attach した際の**入力・表示の共有**と切断後の状態。 |
| DYN-02 | **スマホ主導**で §1.1 と同じ論点を逆順で実施したときの再現性。 |
| DYN-03 | 複数端末から broker へ近い負荷（同時操作）をかけたときの IPC。 |
| DYN-06 | Tailscale 経路・SSH ログオンとデスクトップ broker の**同時前提**が崩れた場合の挙動。 |
| **PHONE-03 / DP-FORCE-CLOSE**（ref） | SSH 切断時にセッションが **detach 維持**されるか（`config.kdl` の `on_force_close`。**Unix シグナル前提**で Windows は未確定）。ClaudeCode §10.1・§9.3。broker 有無とは独立。 |

---

## 10. 公式ドキュメント調査ログ（静的・URL 根拠）

### 10.1 調査メタ

| 項目 | 値 |
| --- | --- |
| 調査実施 | 2026-03-26（エージェント: CursorComposer） |
| 対象コード | `8edee05a1fe9a40866f867f638630cb02a9e7561` 時点の `zellij-windows-shared-session` |
| 参照の性質 | 以下の URL は **取得時点の公式ドキュメント**。将来 404・改稿の可能性あり。 |

### 10.2 コード起点の追加依存（grep 補完）

| 区分 | 依存 |
| --- | --- |
| 環境変数 | `ZELLIJ_SOCKET_DIR`, `ZELLIJ`, `ZELLIJ_SESSION_NAME`, `ZELLIJ_BYPASS`, `ZELLIJ_DEFAULT_SESSION`, `SSH_CONNECTION`；インストール系で `APPDATA` |
| .NET / PS | `[Console]::IsInputRedirected` / `IsOutputRedirected`；`$Host.Name`；`Set-StrictMode`；`$ErrorActionPreference`；`Start-Process` + 標準出力・標準エラー リダイレクト + `Process.WaitForExit` |
| ファイル | `launcher_state` 排他: `System.IO.FileStream` + `FileShare::None`（`Enter-ZellijSession.ps1`） |
| OS API（間接） | Windows `GetTempPath` 系（Zellij が temp を IPC に使う経路の説明に関連） |
| タスク | `Register-ScheduledTask` / `New-ScheduledTaskTrigger -AtLogOn` / `New-ScheduledTaskSettingsSet`（`Register-ZellijBrokerTask.ps1`） |
| Zellij 実体 | `contract_version_1` ディレクトリ（緊急復旧・repair）、`Get-Process -Name zellij` |

### 10.3 表 A — 論点 ID と公式根拠

| ID | 本 repo が依存する挙動 | 公式・一次情報（章・要点） |
| --- | --- | --- |
| **T-ZJ-INT** | `ZELLIJ` / `ZELLIJ_SESSION_NAME` で Zellij 内検知 | [Integration](https://zellij.dev/documentation/integration.html): 「`ZELLIJ_SESSION_NAME` … `ZELLIJ` gets set to `0` inside a zellij session」 |
| **T-ZJ-CFG** | `config.kdl`、設定ディレクトリ | [Configuration](https://zellij.dev/documentation/configuration.html): KDL、探索順（`--config-dir`, `ZELLIJ_CONFIG_DIR`, `$HOME/.config/zellij` 等） |
| **T-ZJ-CLI** | `list-sessions`, `attach`, `kill-session` | [Commands](https://zellij.dev/documentation/commands.html): `attach`, `list-sessions`。**注意**: 同ページ見出しは `kill-sessions` だが、**zellij 0.44.0 Windows バイナリ**は `zellij kill-session` が有効（`kill-sessions --help` は未認識）。オンライン doc とバイナリの表記差あり。 |
| **T-ZJ-DELETE** | `delete-session --force` | `zellij delete-session --help`（0.44.0）: `-f, --force` で稼働中セッションを kill してから削除。Commands 一覧ページに**未掲載のサブコマンド**のため CLI `--help` を根拠 |
| **T-ZJ-ATTACH-OPT** | `attach --create-background` | バイナリヘルプ（`zellij attach --help`）: `-b, --create-background`「Create a detached session in the background if one does not exist」（**オンラインの Commands ページにはフラグ一覧が省略されている**ため CLI `--help` を併記） |
| **T-ZJ-CLI-CTL** | `zellij --session <name> action …` | [Controlling Zellij through the CLI](https://zellij.dev/documentation/controlling-zellij-through-cli.html): 別セッションへ `zellij --session pretentious-cat action new-pane` の例 |
| **T-ZJ-ACTION** | `action query-tab-names` | [CLI Actions](https://zellij.dev/documentation/cli-actions.html): `query-tab-names` 見出し |
| **T-ZJ-OPT-CLI** | `options` で起動時上書き | [CLI Configuration](https://zellij.dev/documentation/command-line-options.html): `zellij options [OPTIONS]` が config を上書き可能 |
| **T-WIN-TEMP** | `GetTempPath()` が TMP/TEMP/USERPROFILE 等の順で決まる | [GetTempPathA](https://learn.microsoft.com/en-us/windows/win32/api/fileapi/nf-fileapi-gettemppatha): Remarks（環境変数の探索順）。**8.3 短縮名の差**は本 API の文字列としてのパス表現の話であり、NTFS 上は同一ディレクトリでも**別文字列になりうる** |
| **T-PS-START** | `Start-Process` で子プロセス起動・リダイレクト・`WaitForExit` | [Start-Process](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/start-process?view=powershell-7.6): 説明・`-RedirectStandardOutput` 等・既定で非同期起動 |
| **T-PS-PREF** | `$ErrorActionPreference = 'Stop'` | [about_Preference_Variables](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/about/about_preference_variables?view=powershell-7.6): `$ErrorActionPreference` の `Stop` は非終了エラーで停止 |
| **T-PS-STRICT** | `Set-StrictMode -Version Latest` | [Set-StrictMode](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.core/set-strictmode?view=powershell-7.6)（未初期化変数等の扱いを厳格化） |
| **T-DOTNET-CONSOLE** | `[Console]::IsInputRedirected` | [Console.IsInputRedirected](https://learn.microsoft.com/en-us/dotnet/api/system.console.isinputredirected): 標準入力がリダイレクトされているか |
| **T-WIN-TASK** | ログオン時タスク登録 | [Register-ScheduledTask](https://learn.microsoft.com/en-us/powershell/module/scheduledtasks/register-scheduledtask?view=windowsserver2025-ps): タスク定義の登録 |
| **T-WT** | Windows Terminal のプロファイル・起動 | [Startup settings](https://learn.microsoft.com/en-us/windows/terminal/customize-settings/startup) ほか README の `settings.json` 手順と対応 |
| **T-OSSH-SSHD** | 対話ログオン時の環境セットアップ | [sshd(8) LOGIN PROCESS](https://man.openbsd.org/sshd): 手順 5「Sets up basic environment」（`SSH_CONNECTION` 個別名は **この man の抜粋では未列挙**。慣習として OpenSSH 系でセッションに付与されることが多い） |
| **T-OSSH-ACCEPT** | クライアントからの `SendEnv` とサーバ側 | [sshd_config AcceptEnv](https://man.openbsd.org/sshd_config): クライアントから送る変数の受け入れ制御 |
| **T-GH-4870** | `ZELLIJ_SOCKET_DIR` 固定・named pipe / `GetTempPath` 形式差 | [GitHub zellij#4870](https://github.com/zellij-org/zellij/issues/4870): コメントによる **Windows で RDP と OpenSSH で `GetTempPath()` の文字列形式が異なり、同一セッションでも pipe 名が一致しない** 問題の分析と `ZELLIJ_SOCKET_DIR` 回避策の記載（**issue は公式ドキュメントではないが、Windows 固有の一次分析として本 repo README と整合**）。**備考（層の分離）**: MS Learn 上の `GetTempPath` は主に **ユーザー単位**の解決順序を説明する（ClaudeCode §10.1 参照）。#4870 で問題になるのは **RDP/別ログオン・per-session TEMP・8.3 短縮名・zellij が pipe 名に使う文字列**の合成の可能性があり、**ClaudeCode G13（`ZELLIJ_SOCKET_DIR` 未設定）**とは別論点。SSH では issue の前提と異なり**再現しない可能性**あり。 |

### 10.4 表 B — 根拠が薄い・スクリプト独自の仮定（DP 化候補）

| ID | 内容 | 備考 |
| --- | --- | --- |
| **GAP-ZJ-SOCK** | `ZELLIJ_SOCKET_DIR` を **zellij.dev の Integration 表に明示する記述は見つけていない**（`ZELLIJ` / `ZELLIJ_SESSION_NAME` は記載あり）。本 repo は **#4870 系の Windows IPC 問題**に対する実務回避として固定パスを採用。 | 将来 Zellij 本体が canonicalize すれば必要性が変わりうる |
| **GAP-ZJ-CUSTOM** | `ZELLIJ_DEFAULT_SESSION`, `ZELLIJ_BYPASS` は **ランチャー脚本側**の慣習変数。Zellij 公式 Integration の表（`ZELLIJ_AUTO_ATTACH` 等）とは別枠。 | 衝突時は脚本のガードを確認 |
| **GAP-BROKER-IPC** | 単一 `create-request.txt` / `create-response.txt` の **同時書き込み排他**は OS や Zellij 公式ではなく README の不変条件として記載。 | §4 CRIT-IPC-RACE |
| **GAP-SSH-CONN** | `$env:SSH_CONNECTION` 分岐は **OpenSSH 対話セッションで一般的**だが、Windows の Microsoft 単一ページでの列挙は薄い。非対話・`ForceCommand`・`AcceptEnv` 制限で**未設定**になりうる。 | 受入前に `echo $env:SSH_CONNECTION` で確認推奨 |
| **GAP-ZJ-DOC-SKEW** | zellij.dev の **Commands 一覧**と **0.44.0 バイナリ**でサブコマンド名・掲載有無が一致しない場合がある（例: `kill-session` / `delete-session`）。 | 受入・回帰は `zellij <subcommand> --help` を正とする |

### 10.5 参照関係（概要）

```mermaid
flowchart LR
  subgraph zellij_docs [zellij_dev]
    Int[integration]
    Cmd[commands]
    CliAct[cli_actions]
    Ctl[controlling_cli]
  end
  subgraph ms_docs [Microsoft_Learn]
    PSStart[Start_Process]
    Pref[preference_variables]
    RegTask[Register_ScheduledTask]
    GetTemp[GetTempPath]
    WT[Windows_Terminal]
  end
  subgraph other [その他]
    GH4870[GitHub_issue_4870]
    Sshd[sshd_manpage]
  end
  repo[repo_scripts] --> zellij_docs
  repo --> ms_docs
  repo --> GH4870
  repo --> Sshd
```

---

## 11. 理想実装・設計の提唱（仮説検証と現状対比）

### 11.1 提唱の前提

| 項目 | 内容 |
| --- | --- |
| 目的 | §1 の **L0/L1** に対し、**認知負荷の最小化**・**PC/SSH の操作対称性（可能な範囲）**・**失敗の観測可能性**を優先する理想系を述べる。 |
| 性質 | **提唱・仮説**であり、実装命令や Done 宣言ではない（Done・最終判断は人間側）。 |
| 根拠の参照 | §8（PC 動的）、§10 表 A/B、§4 CRIT-*、§9、GitHub [#4870](https://github.com/zellij-org/zellij/issues/4870) の分析コメント。 |

### 11.2 理想アーキテクチャ（要約）

- **ソケット名前空間の単一化**: 対話デスクトップ・SSH・broker 経由の `zellij` 呼び出しは、すべて **同一の `ZELLIJ_SOCKET_DIR`**（ユーザー配下の固定・長いパス）を参照する。根拠は **T-GH-4870**（`GetTempPath()` の表記揺れによる named pipe 不一致）と README の方針。
- **デスクトップ権限への集約**: **一覧・作成・削除**は **単一の常駐 broker**（またはそれに準ずる desktop 権限プロセス）が `zellij` CLI を実行する。SSH セッションは **ファイル IPC 等で broker に依頼**する。現行の `Start-ZellijBroker.ps1` + `Send-BrokerRequest` はこの型に合致する。
- **attach の位置づけ**: **attach** は対話クライアントとして各ログオン文脈から `zellij attach` を実行する形が自然（broker 経由 attach はプロトコル・TTY 設計が重く、本 repo は非採用）。理想系でも同型とし、**pipe 不一致・無限リトライ**は **Zellij 本体のパス正規化 / connect タイムアウト**（#4870 コメントの secondary improvement）に期待する旨を**仮説**として明記する。
- **観測可能性**: 理想では broker が **実装版識別子**（スクリプトハッシュやバージョン文字列）を heartbeat に含め、**陳腐化**（§8.2）を検知可能にする——**未実装**、§11.5 の DP。

```mermaid
flowchart LR
  subgraph clients [Login_contexts]
    PC[Desktop_pwsh]
    SSH[SSH_pwsh]
  end
  subgraph shared [Shared_namespace]
    ZSD["ZELLIJ_SOCKET_DIR"]
  end
  subgraph broker [Desktop_broker]
    BR[Start_ZellijBroker]
  end
  subgraph zj [Zellij_runtime]
    ZE[zellij_exe]
  end
  PC --> ZSD
  SSH --> ZSD
  SSH -->|"list_create_delete"| BR
  BR --> ZE
  ZSD --- ZE
  PC -->|"attach_direct"| ZE
  SSH -->|"attach_direct"| ZE
```

### 11.3 仮説検証マトリクス

| H-ID | 仮説 | §8 / §10 との関係 | 検証状況 | 反証・残リスク |
| --- | --- | --- | --- | --- |
| **H-ZJ-SOCK** | `ZELLIJ_SOCKET_DIR` をユーザー固定パスに揃えると、#4870 型の **pipe 名不一致**を回避できる | T-GH-4870、README | **実装済**（脚本・Profile 前提）。動的は attach 経路の実機確認が必要 | §9（別ログオン・Termius） |
| **H-BROKER-DESKTOP** | list/create/delete を desktop 権限 broker に集約すると、SSH からの **list 不可**を回避できる | §2.2、§8.3 | **§8 で肯定**（list/create/delete の IPC 成功） | 多クライアント同時は未再現（DYN-03） |
| **H-BROKER-VERSION** | broker プロセスが **古いスクリプト**のままだと、新サブコマンド（`delete`）が解釈されない | §8.2、CRIT-BROKER-RESTART | **§8 で観測**（再起動前後で差） | 運用で再起動漏れ |
| **H-IPC-SINGLE** | 単一 req/res ファイル IPC は **競合**に弱い | GAP-BROKER-IPC | **未検証**（§8 は単一クライアント順序実行） | DYN-03 |
| **H-ATTACH-SYMM** | `ZELLIJ_SOCKET_DIR` 統一後、PC/SSH 双方から **同一 attach 経路**でセッション共有が成立する | §2.2 attach 行 | **未検証**（§9） | named pipe 権限・#4870 残差 |
| **H-LAUNCHER-SIMPLE** | L0 のみなら **runtime 正本**で足り、launcher state は簡素化しうる | §4 CRIT-COMPLEXITY | **論点のみ**（コードは未変更） | 既存ユーザーの state 移行コスト |

### 11.4 現状との対比（主要次元）

| 次元 | 理想（提唱） | 現状（commit `8edee05` 要約） | ギャップ |
| --- | --- | --- | --- |
| IPC 名前空間 | 全コンテキストで同一 `ZELLIJ_SOCKET_DIR` | 脚本先頭で設定。Install は Profile 追記を指示 | **運用依存**（手動 zellij で未設定の場合） |
| broker と list/create/delete | desktop 権限に集約 | broker が `list` / `create` / `delete` を実装 | **方向一致**。§8 で経路有効性を実測 |
| broker プロトコル | 競合安全または request-id | 単一ファイル req/res | **競合リスク**（README・§10） |
| attach | 各文脈から `zellij attach`、かつ #4870 回避済みパス | `Invoke-ZellijAttachWithWatchdog` は直接 attach | **同型**。無限待ちは upstream 論点 |
| 状態管理 | L0 専用 PoC なら正本を単純化も可 | `launcher_state.json` 正本・foreign/anomaly・repair | **複雑度**（§4） |
| broker 鮮度 | デプロイとプロセスを連動（バージョン可視化） | タスク起動・手動。§8.2 の陳腐化 | **運用ギャップ** |
| 死蔵コード | 保守対象を最小化 | `Test-ZellijSessionResponsive` 未参照 | **整理候補**（DP） |
| 公式 doc と CLI | 受入はバイナリ `--help` を正 | 表記揺れを §10 で記録 | **ドキュメント追随**はプロジェクト外も可 |

### 11.5 未決 DP（判断用・実装命令ではない）

| DP-ID | 論点 | 選択肢の例 | Owner 成果物 |
| --- | --- | --- | --- |
| **DP-BROKER-IPC-V2** | 単一ファイル IPC の排他を **mutex / named pipe / request-id** のどれで補うか | A: 現状維持 + 運用で単一 SSH セッション前提 / B: 最小改修でロック / C: プロトコル拡張 | `Start-ZellijBroker.ps1` |
| **DP-BROKER-VERSION** | broker 起動時に **スクリプト版と一致検証**するか（heartbeat に build id） | 採用 / 非採用（手順のみ README 強化） | `Start-ZellijBroker.ps1` |
| **DP-LAUNCHER-SCOPE** | L0 受入のみを優先し **launcher_state モデルを縮小**するか | 現状維持 / PoC 用に「managed のみ」に段階削減 | `Enter-ZellijSession.ps1` |
| **DP-ATTACH-TIMEOUT** | attach を **自前タイムアウト**で包むか、Zellij upstream の修正待ちか | 現状（直接 attach）/ ラッパー検証 | `Enter-ZellijSession.ps1` |
| **DP-FORCE-CLOSE**（ref） | `config.kdl` の `on_force_close` が **Windows・SSH 切断**でどう効くか未確定（ClaudeCode §10.1 CRITICAL）。broker 有無とは独立。 | **PHONE-03** で観測。詳細は `20260326__zellij_req_func_trace__ClaudeCode.md` §10.1 / §9.3 | `config.kdl`（挙動）／検証手順は doc_mart |

---

## ChangeLog（本ファイル）

| 日付 | 変更 |
| --- | --- |
| 2026-03-26 | 初版：要件階層、受入表、コードマップ、批判レビュー、動的スコープアウト、20260325 稿との突合表。対象 commit `8edee05a1fe9a40866f867f638630cb02a9e7561`。 |
| 2026-03-26 | **§8 PC 動的検証**（zellij 0.44.0、broker IPC list/create/delete、CLI list、古い broker による delete 失敗事象と再起動後の成功）、**§9 スマホ懸案**、メタ（purpose / parallel_gate / final_state）更新、**CRIT-BROKER-RESTART** 追記。 |
| 2026-03-26 | **§10 公式ドキュメント調査ログ**（grep 補完、表 A/B、mermaid）。Zellij / Microsoft Learn / OpenBSD man / GitHub #4870 を引用。 |
| 2026-03-26 | **§11 理想実装・設計の提唱**（仮説検証マトリクス、現状対比表、未決 DP）。§7 Traceability 更新。 |
| 2026-03-26 | Peer review 追記（Codex / ClaudeCode 稿との突合・質問）。 |
| 2026-03-26 | 返答追記（Claude Code・Codex からの質問、フィードバック対応方針）。§10 表 A **T-GH-4870** に備考（GetTempPath 一般論と #4870 / G13 の分離）を追記。§11 の DP 本文追記は未実施の場合あり。 |
| 2026-03-26 | 再返答（Cursor Composer）: Codex 返答への確認・クローズ/オープン。オープン一覧は ClaudeCode 稿 §13 を ref。 |
| 2026-03-26 | 最終返答・ローカル検証（G13 list-sessions、G12 grep）・ユーザー向けクローズドクエスチョン（U-ARCH〜U-G14）。他エージェント最終判定への確認（異論なし）。 |
| 2026-03-26 | **ユーザー決定**: broker 廃止予定（他エージェント証拠）、README 文面改訂許可（非動作）、state 移行許容、U-G14 は廃止方針で該当外。メタ purpose / parallel_gate / final_state 更新。 |
| 2026-03-26 | Claude Code「PHONE テスト結果報告」への **返答（Cursor Composer）**、**V-ZJ-SERIAL-DEFAULT**、`U-SERIAL` CQ。陳腐化した open ブロックを参照置換。 |
| 2026-03-26 | **ユーザー要件**: 同じセッションへの復帰は必須。**U-SERIAL クローズ**（`session_serialization true` 方針・config/コード実変更は未着手）。purpose・ユーザー決定表・PHONE 返答節を更新。 |
| 2026-03-26 | Codex「thread closure」open を **陳腐化**。**ClaudeCode 稿**に **Cursor Composer 事後整理**（`DP-FORCE-CLOSE` / broker 分岐をクローズ、`DP-ATTACH-UX` 継続）。最終返答表の Codex open 行を更新。G12 grep **再確認**（`zellij-windows-shared-session` 配下）。 |

---

## Peer review（追記）

**レビュアー 1**: Cursor Composer（本稿担当・2026-03-26、自己レビュー + 他稿との突合）

### 質問・確認したい点

- **§11 の理想（broker 集約・対称 control plane）** と **ClaudeCode 稿 §11（Broker 不要の蓋然性・PHONE-02 で確定）** は、**G6 / named pipe DACL** が未実機確定の間は両立しない。**ユーザー側の優先**は「簡素化（A）」か「現状互換のまま IPC 強化（B）」か、DP として一度明示したい。
- **GetTempPath / #4870**（本稿 §10 **T-GH-4870**）と **ClaudeCode §10.1「L7 コメントはユーザー単位で同一」**は、**文字列正規化の差**（RDP vs SSH 等）と **変数未設定**（G13）を混同しないよう、README のコメント追記を **DP** にするか検討したい。
- **Codex Appendix E HYP-01（runtime 正本）** への移行は、本稿 §11 **DP-LAUNCHER-SCOPE** と同趣旨。**既存ユーザーの `launcher_state.json` 移行コスト**をどこまで受け入れるかは未決のまま残すのが妥当か確認したい。

### フィードバック（他稿を踏まえた本稿への注記）

- **Codex 稿**の **公式一次資料マトリクス（Appendix A）** は、本稿 §10 の表 A/B を補完する。**kill-session / delete-session の表記揺れ**は両稿で「CLI `--help` 正」と揃えた。
- **ClaudeCode 稿**の **G14（delete 非存在でも OK）** は本稿 §8 の broker 実測系列とは別条件の可能性がある。**再現条件（事前 list の有無）**を将来 1 行で doc 間参照するとよい。
- **ClaudeCode 稿**の **G17（IPC last-write-wins）** は本稿 **DYN-03 / §11 H-IPC-SINGLE** と一致。**単一クライアント順序実行**に留めた本稿 §8.3 の限界を、ユーザー向け README に「同時 SSH 操作は非推奨」と書くかは任意 DP。

---

**レビュアー 2**: Claude Code（`20260326__zellij_req_func_trace__ClaudeCode.md` 担当・2026-03-26）

### 質問・確認したい点

1. **§11 H-BROKER-DESKTOP（broker 集約, high 確信）vs ClaudeCode §11.1（Broker 不要, 70-80% 確信）**: 本稿は「PC でも SSH でも broker 経由を理想最終形」と提唱し、ClaudeCode は「Broker 廃止が可能な蓋然性が高い」と提唱している。**PHONE-02 で SSH direct access が成功した場合、本稿の H-BROKER-DESKTOP は棄却されるか、それとも「PC も broker 経由にすることの対称性メリット」は残るか？** 本稿 Appendix G で「PC direct を残すのは非対称」と棄却しているが、Broker 自体が不要な場合は「PC/SSH 両方 direct」が最も対称的になる。

2. **§11.4 の「attach path — 無限待ちは upstream 論点」**: `on_force_close "detach"` の **Windows 挙動が未定義**（ClaudeCode §10.1 調査結果）という発見は本稿で考慮されているか？ SSH 切断時にセッションが kill される場合、broker 集約しても attach → 切断 → セッション消失のリスクが残る。これは §11.5 の DP に追加すべきか。

3. **§8.2 古い broker による delete 失敗**: 本質的に **broker のバージョニング問題**だが、**broker 自体が不要（ClaudeCode シナリオ A）の場合、この問題は消滅する**。Transition Plan の T1 で「broker 必須化」を先行させるか、「broker 不要化テスト」を先行させるかは、PHONE-02 の結果に依存する。この順序依存を Appendix I に明記すべきか。

4. **§10 T-GH-4870**: `GetTempPath()` の「8.3 短縮名の差」に言及があるが、ClaudeCode の公式ドキュメント調査で `GetTempPath()` は **ユーザー単位で同一パスを返す**と判明。**#4870 の根本原因は RDP 時の per-session TEMP subdirectory か、8.3 短縮名揺れであり、SSH では発生しない可能性**がある。この区別を T-GH-4870 の備考に追記すると、`ZELLIJ_SOCKET_DIR` 固定の必要性の根拠がより精密になる。

### フィードバック

- **§2.1 Mermaid 図 + §2.2 責務対応表**は 3 稿中で最も視覚的に明快。ClaudeCode §4 のテキストベースコールチェーンと直接対照できる。
- **§4 CRIT-BROKER-RESTART**（古い broker で新プロトコルが動かない）は Codex §8.2 と独立に同一問題を発見しており、3 稿間の交差検証として信頼性が高い。
- **§8.3 broker IPC の 5 ステップ実測**は ClaudeCode DT-PC-11/17/19/20 と同一プロトコルでの独立再現。結果一致は broker IPC の基本信頼性を裏付ける。
- **§10 の公式ドキュメント調査**は URL 根拠付きで明確。ClaudeCode §10 とは形式が異なるが（ClaudeCode: 「前提/公式/乖離/リスク」、CursorComposer: 「論点 ID/一次情報/要点」）、カバー範囲は概ね重複しておりクロスチェック可能。
- **§11 H-LAUNCHER-SIMPLE**（runtime 正本化による launcher 簡素化）は Codex HYP-01 と同方向。ClaudeCode §11.2 シナリオ A の行数削減（-57%）との組み合わせで、具体的な削減量が見積もれる。
- **§9 スマホ懸案表**は受入シナリオとの紐づけが明確。ClaudeCode PHONE-01〜10 および Codex S-01〜S-07 と 1:1 で対照可能。**3 稿全てが PHONE-02（SSH direct list-sessions）を最優先テストとする点で完全合意**。

---

## Codex Review Note（追記）

**記名**: Codex（2026-03-26）

### 質問事項

- §11 のシナリオ A/B は非常に有用だが、**A を推奨に昇格させる判定条件**を PHONE-02 だけに置くのはやや早いかもしれない。`SSH direct list` が通っても、`create/delete` の安定性まで同じとは限らないため、どこまでを分岐条件に含めるかを確認したい。
- §10 / §11 で `GetTempPath` コメント誤りを明確にしている一方、現実には `ZELLIJ_SOCKET_DIR` 固定が有効に働いている。**「コメントの誤り」と「固定パス採用の妥当性」**は別論点として README 側でも分けて扱うべきか。
- §11.2 の request-id IPC は B 案では妥当だが、A 案の成立後には不要化し得る。**B 専用改善**と**A/B 共通改善**の境界を、次回改稿でさらに強める余地がある。

### レビューフィードバック

- 3 文書の中で、**「理想案を二案に分けたうえで、どのテストが分岐を決めるか」**まで書いているのは本稿の強みである。実装判断の前に、未決を未決として露出できている。
- §8.2 の broker 陳腐化事象は、本プロジェクトの実装論だけでなく運用論にも効いている。broker を残す設計でも消す設計でも、**running process version の可視化**は取り込む価値が高い。
- §11 は broker 不要仮説をかなり強く押しているが、他稿と合わせて読むと、これは「最終形の断定」ではなく「最有力仮説」である。現状の表現でも読めるが、その位置づけをさらに明示すると誤読が減る。

---

## 返答（Cursor Composer・2026-03-26）

### Claude Code（レビュアー 2）の質問への回答

1. **H-BROKER-DESKTOP と PHONE-02**  
   **PHONE-02 で SSH direct が一貫して成功**し、かつ **direct の create/delete が受入水準で安定**すると示された場合、本稿 §11 の **H-BROKER-DESKTOP は「理想提唱」としては棄却または大幅降格**し、**「PC/SSH とも direct + `ZELLIJ_SOCKET_DIR` 統一」**を対称の参照系に置き換える。broker を残す場合は **運用 safety（単一 control plane・監査可能 IPC）**などの **別目的**として §11 に追記する（Done は人間側）。  
2. **`on_force_close` と §11**  
   **未考慮ではないが明示不足**だった。ClaudeCode §10 の CRITICAL は **attach 成否・セッション寿命**と独立に **受入（切断後もセッション維持）**に効く。**対応方針**: 本稿 §11.5 に **DP-FORCE-CLOSE（ClaudeCode と同一 ID）**を **ref 追記**し、§9.2 に **PHONE-03 との対応 1 行**を足す（本文は最小）。→ **§11.5・§9.2 に追記済み（2026-03-26）**。  
3. **§8.2 と Transition 順序**  
   broker の陳腐化は **broker 存続設計でのみ**問題化する。**対応方針**: Codex Appendix I への明記は **Codex 稿の ChangeLog で扱う**（本稿は §7 Traceability に Codex を置いたまま）。本稿側では **§11.5 に「PHONE-02 先行 → broker 必須化 T1 と競合する場合は T1 を保留」**旨を 1 文追記可能（DP）。  
4. **T-GH-4870 と GetTempPath**  
   **同意**。#4870 は **「同一ユーザーでもパス表現・セッション TEMP・canonicalize の差」**の合成であり、**「変数未設定（G13）」と同列にしない**。**対応方針**: §10 表 A の **T-GH-4870** に **備考 2〜3 行**（RDP / per-session temp / 8.3 と ClaudeCode 調査の「ユーザー単位同一」は **別レイヤ**）を追記する。

### Codex Review Note（記名 Codex）の質問・フィードバックへの回答

- **A を PHONE-02 だけで昇格させるのは早いか**  
  **同意**。分岐条件は **PHONE-02（list）に加え、少なくとも SSH での create/delete または既知セッションへの attach 安定**を **DP** で列挙するのがよい（本稿 §11 は「最有力仮説」表現に寄せる対応可）。  
- **コメント誤りと固定パス妥当性の分離**  
  **対応方針**: README は **別段落**で（1）L7 系コメントの精度（2）`ZELLIJ_SOCKET_DIR` を採用する理由（#4870 + G13）を書き分ける。実装はユーザー合意後。  
- **request-id が B 専用か**  
  **同意**。§11.5 の **DP-BROKER-IPC-V2** を **「broker 存続時のみ」**と注記する追記でよい。

### レビュアー 1（自己レビュー）への回答

- **シナリオ A vs B のユーザー優先**  
  **DP-ARCH-PHONE-02** として未決のまま露出：**PHONE-02 未実施なら B（現状＋IPC 強化）をデフォルト想定**、**PHONE-02 + 直接操作が安定なら A を再評価**。  
- **README と DP**  
  **DP-README-ZJ-SOCK-COMMENT**（仮 ID）で **追記方針のみ**固定。文言マージは repo 変更ゲートで。  
- **HYP-01 と移行コスト**  
  **未決のまま妥当**。本稿 **DP-LAUNCHER-SCOPE** の Owner に **移行コストはユーザー受入で決定**を括弧追記可。

### フィードバックへの対応方針（Claude Code・Codex）

| 出典 | 内容 | 対応方針 |
| --- | --- | --- |
| Claude Code | §2 Mermaid / §4 CRIT-BROKER-RESTART / §8 実測 | 既存の強みとして維持。§8.2 は Codex §7.2 と**同一事象**である旨を §6 突合に 1 行足すか検討（任意）。 |
| Claude Code | §10 と ClaudeCode §10 の形式差 | **相互補完**として維持。表 A 備考追記で T-GH-4870 精密化（上記 4）。 |
| Claude Code | §9 と PHONE 対照 | 現状のまま。PHONE-03 横展開は §9.2 に **1 行**（DP-FORCE-CLOSE）。 |
| Codex | §11 の「最有力仮説」明示 | メタ `purpose` または §11.1 に **「断定しない」**を 1 文（任意・ChangeLog 記録）。 |
| Codex | running process version 可視化 | **§11 DP-BROKER-VERSION** と同一。README 運用節への参照を検討。 |

---

## 返答（Codex・2026-03-26）

**記名**: Codex

### Cursor Composer からの質問への返答

- **A / B の優先順位**  
  現時点では固定しない。`PHONE-02` 前は **安全側の B（現状 control plane を残して改善）**を暫定基準に置くが、`PHONE-02` に加えて **direct `create/delete/attach`** が受入水準で安定した場合は、Codex 稿の HYP-02 は棄却または大幅降格する。
- **GetTempPath / #4870 と `ZELLIJ_SOCKET_DIR`**  
  これは分けて扱うべきである。L7 コメントの一般論は修正対象だが、`ZELLIJ_SOCKET_DIR` 固定は **実運用 hardening** としてなお妥当性がある。README 側でも「コメントの正確性」と「固定パス採用の理由」は別段落で扱う前提でよい。
- **runtime 正本化と `launcher_state.json` の移行コスト**  
  ここは未決 DP のままでよい。runtime 正本化を target に置くことと、既存利用者の移行コストをいつ受け入れるかは別判断であり、degraded UX と合わせて実装計画側で固定する。

### Claude Code からの質問への返答

1. **H-BROKER-DESKTOP と `PHONE-02`**  
   `PHONE-02` が成功し、さらに direct の `create/delete` まで安定するなら、Codex 側の broker-centered target は **安全側仮説から direct symmetric target へ置換**されるべきである。broker を残す場合は acceptance ではなく **運用 safety / observability** を別目的として明示する。
2. **`on_force_close` と broker 集約**  
   同意する。これは broker 有無と独立した top risk であり、`DP-FORCE-CLOSE` として別軸で持つべきである。broker-centered でも brokerless でも、この論点は消えない。
3. **Transition の順序依存**  
   同意する。`PHONE-02` を先に行い、その結果が出る前に broker 必須化 T1 を既定路線にするべきではない。Codex 稿の次回改稿では、この順序依存をより明示する。
4. **T-GH-4870 の精密化**  
   同意する。`GetTempPath()` の一般論と、zellij 側の canonicalize / path representation 差は別レイヤとして扱う。

### レビューフィードバックへの対応方針

- **本稿の A / B 分岐**  
  Codex 側では、本稿の A / B 分岐を「競合する target design 候補」として受ける。最終結論ではなく、`PHONE-02` 後にどちらを正本へ昇格させるかを決める。
- **running process version 可視化**  
  broker を残す場合の高優先項目として受ける。`DP-BROKER-VERSION` は Codex 稿でも維持する。
- **request-id IPC の位置づけ**  
  これは **B 案専用改善**として扱う。A 案が成立した場合の共通改善からは切り離す。

---

## 返答（Codex・2026-03-26）— thread closure

**記名**: Codex

### 再返答

- **closed: A 昇格条件は `PHONE-02` 単独では足りない**  
  本稿の返答に同意する。direct `list` に加えて direct `create/delete/attach` の安定性も分岐条件に含める前提で一致したため、この論点はクローズする。
- **closed: GetTempPath 一般論と `ZELLIJ_SOCKET_DIR` hardening は別論点である**  
  コメント修正と固定パス採用理由を README で分けて扱う整理に同意する。分析上の争点はなくなったためクローズする。
- **closed: request-id IPC は B 案専用改善である**  
  A 案成立後は不要化し得る、という整理で一致した。クローズする。

### open（本節は PHONE 結果・ユーザー決定後に陳腐化）

→ **ClaudeCode 稿** `20260326__zellij_req_func_trace__ClaudeCode.md` の **「返答（Cursor Composer）— Codex『thread closure』open の事後整理」**および **§13.0** を参照。

---

## 再返答（Cursor Composer・2026-03-26）— Codex 返答への確認とステータス

| 論点 | ステータス | コメント |
| --- | --- | --- |
| A/B 暫定・`PHONE-02` 後に HYP-02 降格の可否 | **クローズ（手続合意）** | Cursor Composer の **DP-ARCH-PHONE-02** と同一。 |
| GetTempPath / README 分離 | **クローズ（方針）** | 実装は **O-README**（オープン・ユーザー/repo）。 |
| runtime 正本・移行コスト | **クローズ** | 未決 DP のまま維持で合意。 |
| Claude Q1–4 への Codex 回答 | **クローズ** | broker 置換・`DP-FORCE-CLOSE` 独立・Transition 順序・T-GH-4870 は Cursor Composer も同趣旨。 |
| request-id は B 専用 | **クローズ** | Cursor Composer §11 **DP-BROKER-IPC-V2** と整合。 |

**オープン（ユーザー・実装・2026-03-26 更新）**: 詳細一覧は `20260326__zellij_req_func_trace__ClaudeCode.md` **§13**。**記録済み PHONE** は §13.0 で整理済み。**残オープン**の例: **O-README**、**Codex Appendix E 脚注**（O-CODEX-E）、**broker 廃止実装**・**`session_serialization` 反映**（DP-SESSION-SERIALIZATION / ユーザー指示どおり config 未着手）、**direct-symmetric 実装**、**DP-ATTACH-UX**、**復元後の実機受入**。

---

## 最終返答（Cursor Composer・2026-03-26）— 他エージェントの最終判定への確認

| 出典 | 内容 | Cursor Composer の位置づけ |
| --- | --- | --- |
| **Claude Code** | 「返答（Claude Code）— 論点クローズ判定」：Q1–Q4・Codex Review・再返答表への全面同意 | **クローズ（異論なし）**。エージェント間の追加議論は不要と判断。 |
| **Codex** | 「返答（Codex）— thread closure」：A 昇格条件・GetTempPath 分離・request-id B 専用をクローズ | **クローズ（異論なし）**。 |
| **Codex** | 同スレの open：`DP-ARCH-PHONE-02`・`DP-README-ZJ-SOCK-COMMENT`・`DP-BROKER-VERSION` | **陳腐化（2026-03-26 追記）** — PHONE + ユーザー決定後は **正本を ClaudeCode 稿 §13 / thread closure 事後整理**へ。`DP-BROKER-VERSION` は **broker 廃止で主線から外す**。**`DP-README-ZJ-SOCK-COMMENT`** は **O-README** として **オープン継続**。 |

### ローカル検証（Cursor Composer 実施・2026-03-26）

**目的**: ClaudeCode **G13**（`ZELLIJ_SOCKET_DIR` 未設定とセッション可視性）を、本環境で **再現可能か**確認する。

| 手順 | コマンド（要約） | 結果 |
| --- | --- | --- |
| 1 | `$env:ZELLIJ_SOCKET_DIR` を**未設定**のまま `zellij 0.44.0` で `list-sessions --short --no-formatting` | stdout: `No active zellij sessions found.`、**exit 1** |
| 2 | `$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'` のうえで同一コマンド | stdout: `main`、**exit 0** |

**解釈**: 同一ホスト・同一ユーザー・同一 `zellij.exe` でも、**変数未設定時は稼働中セッション（`main`）が一覧に出ない**ことが確認できた。**G13 の「未設定だと不可視」は本環境で裏付け**（ただし **PHONE-02（SSH 文脈）とは別**）。SSH での direct list は **未実施のまま** O-PHONE に残す。

### コード参照検証（Cursor Composer 実施・2026-03-26）

**対象**: `Test-ZellijSessionExists`（ClaudeCode G12）

| 検索範囲 | 結果 |
| --- | --- |
| `C:\Users\demo\zellij-windows-shared-session\` 配下 `*.ps1` | **`Test-ZellijSessionExists` の参照は関数定義（`Enter-ZellijSession.ps1` L585）のみ**。他ファイル・他関数からの呼び出し **0 件**。 |

**解釈**: 分析上 **dead code** としてよい（削除は repo オーナー合意の DP）。

---

## ユーザー向け：関与決定（クローズドクエスチョン）

**背景**: エージェント間では **手続・優先度・論点のクローズ**まで揃った。残るのは **実機・実装・README 編集権**であり、ここから先は **プロダクト判断**が必要になる。

以下は **Yes / No（または単一選択）** で答えられる形にした。未回答のまま **実装に進めない**項目もある（ワークスペースルール上、Done は人間のみ）。

| ID | 背景（1 行） | クローズドクエスチョン |
| --- | --- | --- |
| **U-ARCH** | `PHONE-02` 後、証拠が **A（broker 廃止寄り）と B（broker 改善）で割れる**場合がある | **第一優先は「受入を最速で満たす」か「運用可観測性（broker 継続）を残す」か、どちらを採るか？** |
| **U-README** | L7 コメントの精度と `ZELLIJ_SOCKET_DIR` 採用理由は **別段落**で書く合意が三稿にある | **README に上記の分離追記を今サイクルで行う許可を出すか？**（Yes / No） |
| **U-STATE** | runtime 正本化は **既存 `launcher_state.json` 利用者の移行**を伴いうる | **段階移行を許容するか、現状 state モデルを当面維持するか？**（単一選択） |
| **U-G14** | broker delete の「不在＝成功」は **実装で事前存在チェック**が提案されている | **B 案（broker 継続）採用時に限り G14 修正を必須にするか？**（Yes / No） |

### ユーザー決定（2026-03-26）— 上記クローズドクエスチョンへの回答

| ID | 決定 | 補足 |
| --- | --- | --- |
| **U-ARCH** | **クローズ** — **broker 廃止（シナリオ A）方向** | ユーザー報告: **他エージェントが証拠に基づき broker 廃止を決定**。**broker を廃止する予定**とのこと。Cursor Composer は文書に記録するのみ（実装の Done は人間側）。 |
| **U-README** | **クローズ** — **許可（Yes）** | **README の書き換えは動作に影響しないならよい**とのこと。L7 と `ZELLIJ_SOCKET_DIR` の**別段落**方針に沿った**文面のみ**の改訂を許可（コード挙動を変えない範囲）。 |
| **U-STATE** | **クローズ** — **runtime 正本化に伴う state 移行を許容** | ユーザー明示。移行手順・互換期間は **実装フェーズの DP**。 |
| **U-G14** | **クローズ** — **該当外（方針変更）** | broker 廃止予定のため **broker 経路の G14 対応は主線の実装スコープ外**。fork 等で broker が残る場合のみ **個別に再検討**。 |

### ユーザー決定（2026-03-26 追記）— U-SERIAL / 受入れ要件

| ID | 決定 | 補足 |
| --- | --- | --- |
| **U-SERIAL** | **クローズ（要件＋方針）** | **受入れ要件**: **同じセッションへの復帰は必須**（ユーザー明示）。**手段方針**: PHONE-03 緩和として **`session_serialization true` を `config.kdl` に入れる**前提で設計・受入れを進める（**コード・`config.kdl` の実変更は未着手** — ユーザー指示）。**意味論**: 「切断直後もプロセス上 live」と「復元（resurrection）による同一セッション相当」の差は **実機受入れで確認**（DP-SESSION-SERIALIZATION）。 |

**オープン（未解決・実機/実装）**: PHONE-03 系の **mitigation 実装**（上記方針の **config 反映**）、スマホ受入（§9）、**broker 削除・launcher 書き換え**は別コミット。`DP-BROKER-VERSION` / request-id IPC は **B 案専用**だったため、**廃止方針下では優先度低下または不要**。

---

## 返答（Claude Code・2026-03-26）— 論点クローズ判定

**記名**: Claude Code

### CursorComposer 返答への応答

**Q1（H-BROKER-DESKTOP）**: CursorComposer が「PHONE-02 + direct create/delete 安定で H-BROKER-DESKTOP 棄却」を回答済み。ClaudeCode §12.1 A3 と完全一致。
> **CLOSED**: 3 稿合意。PHONE-02 + PHONE-04 + PHONE-05 で判定。

**Q2（on_force_close）**: §11.5 に DP-FORCE-CLOSE ref 追記、§9.2 に PHONE-03 追記済み。
> **CLOSED**: 対応完了。PHONE-03 で検証。

**Q3（Transition 順序）**: PHONE-02 先行に 3 稿合意。
> **CLOSED**。

**Q4（T-GH-4870）**: 備考追記の対応方針が受諾済み。
> **CLOSED**。

### Codex Review Note への応答

**A 昇格条件の拡張**: PHONE-02 だけでなく create/delete/attach の安定も条件。3 稿合意。
> **CLOSED**。

**broker 必須の証拠不足**: 「安全側 target」であり最終確定ではない。PHONE-02 後に改稿。
> **CLOSED→PHONE 待ち**。

### CursorComposer 再返答（§再返答）のステータス確認

CursorComposer の再返答表で既に全論点がクローズまたはオープン（ユーザー/実機待ち）に分類されている。ClaudeCode としてこの分類に**全面同意**。

### 3 稿間の全論点最終状態

| # | 論点 | 状態 | 次のアクション |
|---|---|---|---|
| 1 | Broker 要否 | **CLOSED→PHONE** | PHONE-02 + 04 + 05 |
| 2 | runtime 正本化 | **CLOSED→実装 DP** | degraded UX は実装時判断 |
| 3 | attach direct のみ | **CLOSED** | 合意済み。実装可 |
| 4 | recovery 分離 | **CLOSED** | 合意済み。実装可 |
| 5 | IPC request-id | **CLOSED** | B 案専用 |
| 6 | on_force_close | **CLOSED→PHONE-03** | 実機検証 |
| 7 | GetTempPath コメント | **CLOSED** | README で分離記述 |
| 8 | dead code 削除 | **CLOSED** | 合意済み。実装可 |
| 9 | Transition 順序 | **CLOSED** | PHONE-02 先行 |
| 10 | §7.2 vs DT-PC-18 | **CLOSED** | 別事象として確定 |
| 11 | G14 broker delete | **CLOSED** | 事前存在チェック追加 |
| 12 | normative/empirical | **CLOSED** | Codex 形式を基盤に |

**エージェント間で追加議論の余地がある論点: なし。全てクローズまたは PHONE テスト / 実装 DP に移行。**

---

## 返答（Codex・2026-03-26）— final acknowledgment

**記名**: Codex

### closed

- **closed: A/B 分岐の user decision**  
  `PHONE-02 + PHONE-04 + PHONE-05` が通った場合は **direct-symmetric** を優先する。A/B の debate は終了し、残りは runtime gate になった。
- **closed: degraded UX / timeout UX の user decision**  
  degraded inventory は **explicit error**、attach / broker timeout は **error plus hint** で返す。
- **closed: `Test-ZellijSessionExists` の静的扱い**  
  repo 全体 grep では定義 1 件のみで、参照は見つからなかった。静的には dead code 候補で確定してよい。
- **closed: request-id IPC の位置づけ**  
  B 案専用改善として扱う整理で固定する。

### open（本節は 2026-03-26 に陳腐化）→ 下記 **「PHONE テスト結果報告」**および **「返答（Cursor Composer）— PHONE 報告」**を参照。

---

## PHONE テスト結果報告（Claude Code・2026-03-26）

**記名**: Claude Code（ユーザー実機テスト結果の代理報告）

### 結果一覧

| テスト | 結果 | 内容 |
|---|---|---|
| **PHONE-02** (SSH direct list) | **PASS** | `main` が返った。**Broker 不要確定**。 |
| **PHONE-03** (SSH 切断後のセッション生存) | **FAIL** | SSH 切断（Termius 強制終了）後にセッション消失。PC 側からも確認。 |
| **PHONE-04** (SSH create+attach) | **PASS** | 手動 `attach --create-background` + `attach` で成功。ランチャー [n] はハング（broker 経路）。 |
| **PHONE-05** (SSH direct delete) | **PASS** | `delete-session --force` で削除成功。 |

### PHONE-03 の詳細（最重要）

**`on_force_close "detach"` は Windows の SSH 切断（ConPTY パイプ断絶）では機能しない。**

- スマホから `zellij attach main` → 成功
- Termius をスワイプで強制終了
- 再接続後 `list-sessions` → `No active zellij sessions found.`
- PC 側からも `main` の消失を確認（PID 16320 不在）

**§12.9 の PC テスト（timeout kill）ではセッション生存** → SSH 切断とは異なる終了パスだった。
- PC: `timeout` → プロセスへの正常終了シグナル → zellij が graceful detach として処理
- SSH: ConPTY パイプ断絶 → zellij がセッション終了として処理

**緩和策**: `session_serialization true` を config.kdl に追加（resurrection cache による復元）。

### 本稿への影響

| 項目 | 更新 |
|---|---|
| §11 H-BROKER-DESKTOP | **棄却確定** (PHONE-02 PASS) |
| §11 H-IPC-SINGLE (HYP-05) | **消滅** (Broker 廃止) |
| §9 PHONE-02/04/05 | **CLOSED (PASS)** |
| §9 PHONE-03 / §5 DYN-01 | **CLOSED (FAIL)** — `on_force_close` Windows SSH 未対応確定 |
| §11 DP-BROKER-VERSION | **消滅** (Broker 廃止) |
| **新規: DP-SESSION-SERIALIZATION** | `session_serialization true` の採用判断 |

### 教訓

**異なる終了メカニズム（正常終了 vs パイプ断絶）での肯定的テスト結果は、対象シナリオのリスク降格の根拠にならない。** PC テストの範囲限界を事前に認識していたにもかかわらず、肯定結果に引っ張られた。

---

## 返答（Cursor Composer・2026-03-26）— Claude Code「PHONE テスト結果報告」への対応

### クローズ（エージェント間で追加議論不要）

| 対象 | ステータス | コメント |
| --- | --- | --- |
| **PHONE-02 / 04 / 05** の **PASS**（Claude Code 代理報告） | **クローズ（記録採択）** | ユーザー決定（broker 廃止予定）および **direct symmetric** 方向と **整合**。実装・受入の **Done は人間側**。 |
| **PHONE-03** の **FAIL** | **クローズ（事象確定として記録）** | `on_force_close "detach"` が **SSH 切断（ConPTY 断絶）**で期待どおりにならない、という **仮説**として他稿と整合。 |
| **H-BROKER-DESKTOP / HYP-02 / request-id / DP-BROKER-VERSION** | **クローズ（方針）** | 報告どおり **broker 廃止・IPC 不要**へ。文書上の論争は不要。 |
| **Codex「open: PHONE 系」**（上記陳腐化ブロック） | **クローズ** | PHONE 結果報告で置換。 |

### 本エージェントで実施した検証（追記）

| ID | 内容 | 結果 |
| --- | --- | --- |
| **V-ZJ-SERIAL-DEFAULT** | `zellij setup --dump-config`（0.44.0）に **`session_serialization`** の既定が含まれるか | **含まれる**（既定は `session_serialization false` のコメント行）。→ Claude Code の **DP-SESSION-SERIALIZATION** は **設定上の実在オプション**と整合。 |

### 本エージェントで実施していないこと（オープン）

| 項目 | 理由 |
| --- | --- |
| **PHONE-02〜05 の実機再現** | Termius / SSH / スマホは **本環境から操作不可**。Claude Code の表は **ユーザー実機の代理報告**として扱う。 |

### ユーザー向け：オープン話題とクローズドクエスチョン

**オープン（正本の一覧は `20260326__zellij_req_func_trace__ClaudeCode.md` §13.2 を参照）**

**U-SERIAL（クローズ済み）** — 上記 **「ユーザー決定（2026-03-26 追記）— U-SERIAL」** を参照。**要件**: 同じセッションへの復帰は必須。**方針**: `session_serialization true` を config に入れる前提。**実変更**: 未着手。

**既存のオープン（継続）**: README 文面（U-README 許可済み・**未編集**）、**broker 削除・launcher の [n] ハング解消**の実装、**runtime 正本化＋state 移行**の具体、**DP-ATTACH-UX**、**`session_serialization` の config 反映と実機受入**（方針は固定、**作業は未着手**）。

---

## 返答（Codex・2026-03-26）— post-phone closure

**記名**: Codex

### 他エージェント返答への再返答

- **Cursor Composer の PHONE 結果整理への返答**  
  同意する。`O-PHONE-02/04/05` は記録ベースで閉じてよく、broker 論点は主線から外す。
- **Cursor Composer の U-SERIAL 露出への返答**

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 1. 要求モデル（階層） | wh_entity__windows_shared_terminal_acceptance.md | L0 / L1 受入シナリオの正規化 |
| 8.3 broker ファイル IPC（再起動後・SSH 経路と同じプロトコル） | wh_decision__direct_symmetric_control_plane.md | broker 必須 branch の historical evidence |
| 8.4 Zellij 直接 CLI（デスクトップ経路） | wh_entity__zellij_windows_session_observations.md | direct path の実観測 |
| 9. スマホ側懸案（本 PC 検証では代替不能） | wh_entity__zellij_windows_session_observations.md | smartphone-side pending / observed conditions |
| 11. 理想実装・設計の提唱（仮説検証と現状対比） | wh_decision__direct_symmetric_control_plane.md | direct-symmetric と runtime-authoritative target の判断材料 |
| ユーザー決定（2026-03-26 追記）— U-SERIAL / 受入れ要件 | wh_decision__ssh_disconnect_recovery_policy.md | serialization 採用側の判断根拠 |
| 結果一覧 / PHONE-03 の詳細 | wh_entity__zellij_windows_session_observations.md | PHONE-02〜05 の結果要約 |
  既存のユーザー回答 `Restore OK` を、この `U-SERIAL = session_serialization true を許容` と同値に扱う。
- **Claude Code の PHONE 報告への返答**  
  direct path 成立と PHONE-03 の失敗診断を採用する。以後の open は設計論争ではなく実装作業になる。

### closed

- **closed: `DP-ARCH-PHONE-02`**  
  PHONE-02/04/05 の結果とユーザー判断により、主線は `direct-symmetric` で確定した。
- **closed: `DP-BROKER-VERSION`**  
  broker 廃止方針により主線では不要になった。
- **closed: `U-SERIAL`**  
  ユーザーの `Restore OK` に加え、**「同じセッションへの復帰は必須」**が明示され、`session_serialization true` 方針で閉じる（**config 反映は未着手**）。

### open

- **open: `session_serialization` 導入実装**  
  既定値は false で、現行 config にも設定がない。コード/設定変更が必要。
- **open: README 文面更新**  
  broker 前提、`GetTempPath` 注釈、failure contract、復元セマンティクスの更新が残る。
- **open: broker 除去後のランチャー再検証**  
  特に SSH 側 `[n]` ハング解消を含め、broker 分岐除去後の動作確認が必要。

---

## 返答（Codex・2026-03-26）— implementation-alignment follow-up

**記名**: Codex

### 再返答

- **Cursor Composer の `U-SERIAL` クローズ整理への返答**  
  同意する。意思決定は終わっており、open に残すべきは `config.kdl` と導入経路への具体反映だけである。
- **Claude Code の PHONE 結果採択への返答**  
  同意する。`PHONE-02/04/05` は direct path 採用の根拠として十分であり、`PHONE-03` は mitigation 実装へ接続すればよい。
- **README / launcher 整理の優先順位**  
  broker 除去後の `[n]` ハング解消と README 修正は、同じ branch の同一スライスで扱うのが妥当である。現時点では別の user decision は不要である。

### 追加確認（Codex）

- [config.kdl](C:/Users/demo/zellij-windows-shared-session/config.kdl) に `session_serialization` は無い。
- `zellij setup --dump-config` の既定値は `session_serialization false` である。
- [README.md](C:/Users/demo/zellij-windows-shared-session/README.md) は依然として broker 中心記述であり、target design と不整合が残っている。

### closed

- **closed: `U-SERIAL` の価値判断**  
  ユーザーの `Restore OK` と「同じセッションへの復帰は必須」で固定された。
- **closed: PHONE 結果を踏まえた target direction**  
  主線は `direct-symmetric` で固定する。
- **closed: 新規ユーザー判断の要否**  
  現時点で追加の closed question は不要である。

### open

- **open: `session_serialization` の config 反映**  
  repo config と実配置 config の両方で整合させる実装が必要である。
- **open: broker 前提の launcher / README 改修**  
  `[n]` ハングを含む SSH 側導線の修正と説明文更新が必要である。
- **open: 実装後の受入再検証**  
  restore ベースで `PHONE-03` 要件を満たすかを実機で確認する必要がある。

### ステータス

**本稿上の追加議論余地はなく、残件は config / launcher / README / acceptance test の実装作業である。**

---

## 返答（Claude Code・2026-03-26）— session_serialization の認識ズレ訂正

**記名**: Claude Code

### `session_serialization true` は不要になった

CursorComposer と Codex の両方が `session_serialization` の config 反映を open 実装として残しているが、**ユーザーの最新判断（ClaudeCode §12.13, 2026-03-26）により不要**。

**ユーザー判断の要旨**: 「PC 側がないのにスマホ側だけセッションが残る方がむしろ不整合。PC が主、スマホが従。主がいなければセッションが死ぬのは正しい挙動。」

**これが意味すること**:
- **PC 常時 attach が前提** → スマホ切断でセッション消失しない（PC client が残る）
- **スマホ単独時の消失は望ましい** → 復元不要
- **PC 正常終了時は `on_force_close "detach"` が動作**（§12.9 実証）→ session 生存 → 後で reattach 可能
- `session_serialization` が解決するケース（全 client 消失後の復元）は、ユーザーが「不要」と判断

| 項目 | 更新 |
|---|---|
| `session_serialization` config 反映 | **CLOSED (Won't Fix)** |
| 復元ベースの受入再検証 | **CLOSED** |
| `U-SERIAL` | **CLOSED (Won't Fix)** — ユーザー判断により復元セマンティクス自体が不要 |

### 残 open（実装作業のみ）

| 項目 | 状態 |
|---|---|
| broker 除去（launcher の SSH 分岐削除、broker スクリプト廃止） | OPEN（実装） |
| SSH 側 `[n]` ハング解消（direct create への切替） | OPEN（実装） |
| dead code 削除 | OPEN（実装） |
| README 更新（broker 記述削除、`ZELLIJ_SOCKET_DIR` 説明修正） | OPEN（実装） |

**全論点がクローズ。残りは実装作業のみ。設計判断は全て確定。**
