# Zellij PC/スマホ共有セッション：静的解析・PC動的観察・公式調査・理想設計（Codex）

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| agent | Codex |
| op_id | op_20260326_001500__zellij_shared_session_codex_analysis |
| traceability | repo + runtime CLI + broker IPC + official docs |
| purpose | PC/スマホ共有セッションの成立条件を、コード・PC実機・公式仕様から切り分ける。コード修正は行わず、次フェーズの修正計画に必要な論点を固定する。 |
| parallel_gate | awaiting_other_agents |
| final_state | wip（スマホ実機未検証、並行エージェントの文書統合待ち） |
| ref_wh | なし |
| artifacts | `C:\Users\demo\zellij-windows-shared-session\`、`C:\Users\demo\Documents\PowerShell\`、`C:\Users\demo\.local\share\zellij\` |

---

## Phase A — 静的解析（コードベース）

### 正本パス

| パス | 役割 |
| --- | --- |
| `C:\Users\demo\zellij-windows-shared-session\Enter-ZellijSession.ps1` | 共通ランチャー |
| `C:\Users\demo\zellij-windows-shared-session\Start-ZellijBroker.ps1` | desktop 側 broker |
| `C:\Users\demo\Documents\PowerShell\Enter-ZellijSession.ps1` | 実配置ランチャー |
| `C:\Users\demo\Documents\PowerShell\Start-ZellijBroker.ps1` | 実配置 broker |
| `C:\Users\demo\.local\share\zellij\launcher_state.json` | launcher state 正本 |
| `C:\Users\demo\.local\share\zellij\broker\` | broker request/response/pid/heartbeat |

### baseline で確定した事実

| 項目 | 結果 |
| --- | --- |
| repo branch / HEAD | `fix/attach-timeout-watchdog` / `fb2e84d` |
| 未コミット差分 | `Enter-ZellijSession.ps1` のみ |
| repo と実配置の一致 | `Enter-ZellijSession.ps1` / `Start-ZellijBroker.ps1` ともに SHA256 一致 |
| broker PID | `45224` |
| launcher state | `test`, `smptest`, `PCtest`, `main` が managed |

### 実装の責務分割

| 層 | 役割 | 現状 |
| --- | --- | --- |
| launcher | state 正本、メニュー、default/existing/new/delete/repair、attach 前 health、emergency reset | `Enter-ZellijSession.ps1` に集中 |
| broker | desktop 権限での `list` / `create` 仲介、heartbeat、task 起動前提 | `Start-ZellijBroker.ps1` |
| runtime | `zellij.exe` 本体と `ZELLIJ_SOCKET_DIR` 配下の session | `.local\bin\zellij.exe` / `.local\share\zellij\` |

### 静的所見

| ID | 内容 | 根拠 |
| --- | --- | --- |
| DP-BROKER-SCOPE | broker は `list` / `create` のみ。`action` / `kill` / `delete` / `attach` は仲介しない | `Start-ZellijBroker.ps1` の request parser と switch |
| DP-SSH-HEALTHCHECK | health check は `Invoke-ZellijWithTimeout -Arguments @('--session',$Name,'action','query-tab-names')` を直接呼ぶ。SSH 分岐がない | `Enter-ZellijSession.ps1` 779-810 |
| DP-SSH-DELETE | `Remove-OneManagedSession` は `kill-session` / `delete-session` を常にローカル CLI で実行する | `Enter-ZellijSession.ps1` 1533-1575 |
| DP-SSH-ATTACH | SSH では probe skip で `& zellij attach` に直行する | `Enter-ZellijSession.ps1` 833-843 |
| DP-FILE-IPC | broker request/response は単一ファイル。request-id や multi-client 排他がない | `create-request.txt` / `create-response.txt` 固定 |

### コードから見える現在の問題設定

1. 共有の核要件は `list` / `create` / `attach` / `delete` の対称性である。
2. ところが実装は `list` / `create` だけを broker 化し、`health` / `delete` は local CLI に残している。
3. そのため SSH 側で named pipe ACL 差が出ると、共有要件より先に health/delete が詰まる設計になっている。

---

## Phase B — 動的観察が必要な論点

| ID | 観察対象 | なぜ必要か |
| --- | --- | --- |
| D1 | `zellij --session <name> action ...` の実挙動 | 現 health check の根拠であり、実装の正否を左右する |
| D2 | `attach --create-background` の戻りと可視化タイミング | create 成功後 verify の前提 |
| D3 | `delete-session -f` / `kill-session` の active session に対する挙動 | delete 導線の正否 |
| D4 | `Start-Process -NoNewWindow attach` probe の挙動 | watchdog 仮説の前提 |
| D5 | broker `list` / `create` の desktop runtime 反映 | SSH 経路の最低要件 |
| D6 | loopback SSH の無対話接続可否 | PC だけで SSH ログオン種別を再現できるか |

---

## Phase C — PC 限定動的試験

実施日: 2026-03-26  
使用隔離セッション名: `codex_20260326_a`, `codex_20260326_b`

### C-1 baseline

| 観察 | 結果 |
| --- | --- |
| `zellij --version` | `zellij 0.44.0` |
| `zellij list-sessions --short --no-formatting` | baseline は `main`、途中から `codex_20260326_a`, `codex_20260326_b` が追加 |
| `launcher_state.json` | `main` 以外に `test`, `smptest`, `PCtest` が残る。今回の `codex_*` は state に入っていない |
| broker heartbeat | fresh |

### C-2 create / list

| ケース | 結果 | 解釈 |
| --- | --- | --- |
| direct `attach --create-background codex_20260326_a` | 長時間戻らず中断。結果として session は runtime に出現 | direct create-background はこのシェルではハング様に見える |
| broker request `create codex_20260326_b` | `OK:create:codex_20260326_b`、その後 `list-sessions` に出現 | broker create は少なくとも desktop runtime 反映までは成立 |
| broker request `list` | `OK:list:main,codex_20260326_a,codex_20260326_b` | broker list は runtime 実体を返している |

### C-3 health / action

| ケース | 結果 | 解釈 |
| --- | --- | --- |
| `zellij --session main action query-tab-names` | 8 秒タイムアウト | 実装が期待する health check はこの環境で成立しない |
| `zellij --session codex_20260326_a action query-tab-names` | タイムアウト | isolated session でも同様 |
| `zellij action query-tab-names` | `Please specify the session name to send actions to.` | session 指定が必要なこと自体は runtime が示す |
| `zellij action --session main query-tab-names` などの variant | `--session` / `--session-name` は subcommand context では無効 | session target の syntax は少なくとも help からは subcommand option ではない |

### C-4 delete / kill

| ケース | 結果 | 解釈 |
| --- | --- | --- |
| `zellij kill-session codex_20260326_a` | exit 1, not found | active session への kill が期待通り動いていない |
| `zellij delete-session -f codex_20260326_a` | 「force killed and deleted」と表示するが exit 2、session は残存 | delete 導線は少なくともこの runtime では不安定 |

### C-5 attach probe

| ケース | 結果 | 解釈 |
| --- | --- | --- |
| `Start-Process -NoNewWindow attach main` → `WaitForExit(3000)` | 3 秒で終了しない | healthy session でも即終了しなかった |
| `Start-Process -NoNewWindow attach codex_20260326_a` → `WaitForExit(3000)` | 3 秒で終了しない | isolated session でも同様 |
| `Start-Process -NoNewWindow attach codex_missing_20260326` | 3 秒以内に exit 1 | missing session は即エラーになる |

### C-6 loopback SSH

| ケース | 結果 |
| --- | --- |
| `C:\Windows\System32\OpenSSH\ssh.exe -o BatchMode=yes -o StrictHostKeyChecking=no localhost exit` | `Permission denied (publickey,keyboard-interactive)` |

結論:

1. PC だけでは smartphone 相当の SSH ログオン経路を再現できなかった。
2. create は broker 経由で前進したが、health / delete / attach probe は現在の実装前提と食い違う。
3. `codex_*` は runtime に残留し、launcher state には未登録の foreign session になっている。

---

## Phase D — 公式仕様調査

### Zellij

- [Controlling Zellij through the CLI](https://zellij.dev/documentation/controlling-zellij-through-cli.html)
  - `zellij --session pretentious-cat action new-pane` という例があり、別 session を CLI から操作すること自体は公式に想定されている。
- [Zellij Commands](https://zellij.dev/documentation/commands)
  - `attach`、`list-sessions` などの基本コマンドは公式 documented。
- [Zellij Action](https://zellij.dev/documentation/cli-actions)
  - `query-tab-names` は action として documented されている。
- [Release v0.44.0](https://github.com/zellij-org/zellij/releases/tag/v0.44.0)
  - `Native Windows Support` と `CLI Automation` が明記されている。今回の観察対象はまさにこの初回 Windows native 系の挙動に重なる。

### Microsoft / Windows

- [Start-Process](https://learn.microsoft.com/en-us/powershell/module/microsoft.powershell.management/start-process?view=powershell-7.5)
  - `PassThru` は `Process` object を返す。
  - `NoNewWindow` は current console window で開始する説明だが、ConPTY 継承保証までは書いていない。
- [Process.WaitForExit(Int32)](https://learn.microsoft.com/en-us/dotnet/api/system.diagnostics.process.waitforexit?view=net-9.0)
  - 指定時間内に process が終了したかを `bool` で返す。
- [Named Pipe Security and Access Rights](https://learn.microsoft.com/en-us/windows/win32/ipc/named-pipe-security-and-access-rights)
  - named pipe は security descriptor / ACL に従って access check される。desktop と SSH の差分仮説と整合する。
- [CreatePseudoConsole](https://learn.microsoft.com/en-us/windows/console/createpseudoconsole)
  - pseudoconsole input/output handle は synchronous I/O 制約がある。
- [OpenSSH Server Configuration for Windows](https://learn.microsoft.com/en-us/windows-server/administration/OpenSSH/openssh-server-configuration)
  - Windows 固有設定があり、SSH 経路は desktop shell と別コンテキストとして扱うのが自然。

### 仕様と実測の差

| 項目 | 公式仕様 | 実測 |
| --- | --- | --- |
| `zellij --session <name> action ...` | 別 session 操作が可能な前提 | `query-tab-names` はこの環境でタイムアウト |
| `delete-session -f` | running session を kill して delete する意図 | active `codex_20260326_a` は exit 2 で残存 |
| `NoNewWindow` | current console window で開始 | probe attach は healthy session でも 3 秒内に終了しなかった |

結論:

1. 問題は「公式に存在しない機能を呼んでいる」だけではない。
2. 公式には想定されている経路が、Windows native 0.44.0 実機では不安定に見える。
3. 従って、現設計は上流仕様への期待値が高すぎる。

---

## Phase E — 理想設計と論証

### E-1 設計の基準

最小要件は次の 4 つだけに戻す。

1. PC とスマホのどちらからでも session を一覧できる。
2. どちらからでも新規 session を作れる。
3. どちらからでも既存 session に attach できる。
4. どちらからでも不要 session を削除できる。

### E-2 提唱

| 論点 | 提唱 | 理由 |
| --- | --- | --- |
| broker scope | `list` / `create` / `delete` を broker 化する | 対称性の核要件に直結するため |
| health check | session-targeted `action` 依存を一旦外し、attach 前 gate ではなく診断モードに格下げする | 公式仕様と実測が噛み合っていないため |
| attach | foreground attach は client 側維持 | TUI 表示は端末側の責務 |
| IPC | request-id 付きの per-request file か JSON queue に変更する | 単一 req/res ファイルは multi-client で壊れやすい |
| launcher state | shared session 操作の結果だけを書き、runtime foreign は明示的に import する | state 正本の考え方は維持できる |

### E-3 いま削ってよいもの

| 機能 | 提案 |
| --- | --- |
| attach 前 health check | 常時 gate から外す。少なくとも Windows native 0.44.0 では optional diagnostic にする |
| `Start-Process -NoNewWindow` probe で healthy / half-dead を見分ける前提 | 現 host では再現しないため、実証されるまで中心ロジックにしない |

### E-4 次フェーズの修正候補

1. `Test-ZellijSessionResponsive` の根拠コマンドを再定義するか廃止する。
2. `Remove-OneManagedSession` を broker 経由 delete に寄せる。
3. broker protocol を request-id 付きにして multi-client race を潰す。
4. smartphone 実機で `main` attach / create / delete / existing / bypass を受入シナリオ順に検証する。

---

## Pending smartphone verification

- スマホから `main` に入れるか
- スマホから新規 session を作れるか
- スマホから作成した session に PC が入れるか
- PC 作成 session にスマホが入れるか
- スマホから delete したとき PC の一覧から消えるか
- スマホから `b` bypass が成立するか

---

## Wait state / next trigger

- 本文書は Codex 単独の調査記録としてここで停止する。
- 他エージェント文書の統合読解と最終コード修正計画は、ユーザー合図後の別フェーズで行う。

---

## ChangeLog

| 日付 | 変更 |
| --- | --- |
| 2026-03-26 | 初版。静的解析、PC限定動的観察、公式仕様調査、理想設計、smartphone pending を統合。 |

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| Phase C — PC 限定動的試験 | （未還元） | 後続の `20260326__zellij_shared_session_static_requirement_mapping__Codex.md` と `20260326__zellij_req_code_map__CursorComposer.md` に包含 |
| Phase D — 公式仕様調査 | （未還元） | 後続の統合文書に包含 |
| Phase E — 理想設計と論証 | （未還元） | 後続の統合文書に包含 |
