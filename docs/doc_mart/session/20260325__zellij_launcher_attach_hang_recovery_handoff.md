# Zellij launcher `main` attach ハングの切り分け・回復導線追加・引き継ぎ

## メタ

| 種別 | 値 |
| --- | --- |
| type | session |
| op_id | op_20260325_224500__zellij_launcher_attach_hang_context_recovery |
| traceability | weak |
| purpose | zellij launcher の `[Enter]` 不発を `create-verify mismatch` と `attach` ハングに分解し、回復導線を追加したうえで未解決点を引き継ぐ |
| final_state | wip |
| ref_wh | なし |
| artifacts | C:\Users\demo\zellij-windows-shared-session\Enter-ZellijSession.ps1; C:\Users\demo\Documents\PowerShell\Enter-ZellijSession.ps1; C:\Users\demo\zellij-windows-shared-session\README.md |

---

## 重要パス（イベント列）

- ユーザー報告「`[Enter]` を押しても `main` に遷移しない」
  -> runtime 調査
  -> `list-sessions` は `cleantest` のみ、`contract_version_1` 不在、`zellij.exe` 多重残留を確認
- `attach --create-background main` は `exit 0` だが `list-sessions` に `main` が出ない
  -> `create-verify mismatch` を再現
  -> bounded verify + emergency reset + repair fallback の計画策定と実装
- 実装後も挙動不変
  -> 調査を継続
  -> `main` 自体は生成され `list-sessions` に出るようになった一方、foreground `attach main` がハングする経路へ障害点が移動
- 追加調査
  -> `contract_version_1\main` の server PID は残存
  -> `zellij --session main action query-tab-names` は**即座に `Tab #1` を返す**（exit 0）が、`zellij attach main` は 3s でタイムアウト
  -> action コマンドと attach は異なるプロトコルパスを通り、action に応答しても attach がハングするサーバー状態が存在すると判明
- `Write-LauncherStateAtomic` の潜在バグを別件として発見
  -> `[IO.File]::Replace(..., $null, ...)` が PowerShell 経由でパスエラー化
  -> `Move-Item -Force` へ修正
- pre-attach health check を追加
  -> managed session attach 前に non-interactive action で応答確認
  -> timeout 時はそのまま foreground attach せず、確認付き emergency reset に誘導
- それでもユーザー体感は「変わらない」
  -> health check（`query-tab-names`）がサーバーに正常応答されるため、health check をすり抜けて foreground attach がそのまま実行されハングする
  -> action プロトコルと attach プロトコルの応答性が一致しないことが根本原因

## 要求の変遷

| 段階 | 内容 |
| --- | --- |
| 初期要求 | `[Enter]` で既定セッション `main` を普通に開けるようにしたい |
| 表面化した問題 | (1) create が成功したように見えて session が可視化されない、(2) session は見えても attach が返らない、(3) repair が `UNINSPECTED` だけになり脱出不能 |
| 本来の要件 | 壊れた zellij runtime に対しても launcher が無言ハングせず、診断または回復導線に落ちること |

## 躓きポイントと解決策

**現象**: `attach --create-background main` が `exit 0` を返すのに `main` が見えない
**試行錯誤**:
1. `list-sessions` / `Get-Process zellij` / `contract_version_1` を突合
2. `create -> verify` を bounded retry に変更
3. verify mismatch 時の emergency reset と one-shot retry を追加
**根本原因**: 壊れた runtime が create 要求を受けたように見せつつ、実際の session 生成まで到達していなかった
**正解ルート**: `create-verify mismatch` を anomaly として扱い、その場で recovery 導線を出す
**教訓**: `exit 0` は session 実在の証拠ではない。zellij では create と可視化確認を分離して扱う必要がある

**現象**: create anomaly を塞いでも `[Enter]` は体感上変わらない
**試行錯誤**:
1. 検証コマンドで `main` を実際に作成
2. `list-sessions` に `main` が出る状態で launcher の経路を再追跡
3. `Attach-ZellijSession` の foreground attach がハングしていると判明
**根本原因**: 問題の所在が `create-verify mismatch` から「visible だが無応答な session への attach」へ移っていた
**正解ルート**: attach 前に session 固有の non-interactive action を短時間で投げ、応答不能なら attach へ進まない
**教訓**: `list-sessions` 可視性だけでは健全性判定にならない。attach 前の health check が必要

**現象**: repair では `UNINSPECTED` しか出ず、自力で抜けられない
**試行錯誤**:
1. `contract_version_1` と PID の突合
2. `Get-CimInstance Win32_Process` による server/client 判別を試行
3. 権限エラーにより判別不能
**根本原因**: この環境では `Get-CimInstance Win32_Process` が `アクセスは拒否されました` で失敗し、server/client 判別ができない
**正解ルート**: 通常 repair の分類を維持しつつ、分類不能時の emergency reset fallback を別導線で追加する
**教訓**: 観測不能な runtime に対しては、分類型 repair だけでは脱出経路が足りない

**現象**: `Write-LauncherStateAtomic` が 2 回目以降の state 更新で落ちる
**試行錯誤**:
1. stack trace から `[IO.File]::Replace()` 呼び出しを確認
2. PowerShell 上で `$null` を渡したときの挙動を単体再現
3. `Move-Item -Force` 置換で回避
**根本原因**: PowerShell/.NET 境界で `$null` が空文字列へ変換され、backup path が空文字扱いになってパスエラー化
**正解ルート**: temp file を同一ドライブ上で `Move-Item -Force` する
**教訓**: state 保存バグは attach ハングの主因ではないが、回復導線の信頼性を壊すので早期修正が必要

## なぜ試行錯誤が連続で外れたか

1. 最初の修正は `create-verify mismatch` には効いたが、実障害がその後 `attach` ハングへ移動した
2. `Write-LauncherStateAtomic` 修正は別件の潜在バグであり、ユーザー体感の「ハング」とは独立だった
3. pre-attach health check は `query-tab-names`（action プロトコル）を使ったが、サーバーは action には応答して attach にだけ応答しない「半死」状態だった。health check が**すり抜ける**ため、foreground attach がそのまま実行されハングする
4. 3 つの修正に共通する誤前提: 「非対話コマンドに応答するサーバーなら attach も成功する」。zellij v0.44.0 Windows はこの前提を破る

## 再現性のある手法

### create anomaly の確認
```powershell
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
zellij list-sessions --short --no-formatting
zellij attach --create-background main
zellij list-sessions --short --no-formatting
```

### visible だが無応答な session の確認
```powershell
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
zellij --session main action query-tab-names
zellij --session main action current-tab-info
```

### runtime 全掃除（対症療法）
```powershell
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
Get-Process zellij -ErrorAction SilentlyContinue | Stop-Process -Force
if (Test-Path (Join-Path $env:ZELLIJ_SOCKET_DIR 'contract_version_1')) {
    Remove-Item (Join-Path $env:ZELLIJ_SOCKET_DIR 'contract_version_1\\*') -Force -ErrorAction SilentlyContinue
}
```

## 現在の判定

- repo HEAD の回復導線は `create-verify mismatch` と `pre-attach health check` の両方を持つ
- repo 版と実機配置版 `Enter-ZellijSession.ps1` は SHA256 一致確認済み
- **health check（`query-tab-names`）はサーバーに正常応答されるため、attach ハングを検出できない**ことが実証済み
- zellij v0.44.0 Windows のサーバーは action プロトコルには応答するが attach プロトコルには応答しない「半死」状態に入ることがある
- 未解決点は **attach プロトコル自体の応答性を非対話で検証する手段がない** こと

## 引き継ぎポイント

1. **action と attach のプロトコル乖離**: `query-tab-names` 等の action コマンドは health check として不十分。attach プロトコル自体をテストする非対話手段が zellij v0.44.0 にない
2. **方向性の候補**:
   - (a) attach 自体をタイムアウトで包む（ターミナル I/O を保ちつつハング検出する方法が必要）
   - (b) attach 開始後に別スレッド/ジョブで監視し、一定時間内に確立しなければ kill
   - (c) 運用的妥協: attach ハング時に Ctrl+C → `[r]` repair で復旧する導線整備
3. **対症療法**: 全 zellij kill → 再作成で復旧可能（`Invoke-ZellijEmergencyReset` が使える）

## DP（未決の隔離）

- DP-20260325-001: action プロトコルと attach プロトコルの応答性が一致しないサーバー状態を、非対話で検出する手段があるか / 隔離: A停止
- DP-20260325-002: foreground attach 自体の timeout/abort 手段を持つか（ターミナル I/O との両立） / 隔離: B外部化
- DP-20260325-003: `pipeline_index.yaml` を full regenerate する専用スクリプトを常設するか / 隔離: B外部化

## ChangeLog

- 2026-03-25: 初版作成
- 2026-03-25: 事実誤認を修正（op_20260325_230000__attach_hang_session_record_correction）— query-tab-names は timeout ではなく即座に応答する事実、「旧 launcher 誤認」仮説を「health check すり抜け」に修正、引き継ぎポイントを実証結果に合わせて書き換え

## WH還元マップ

| mart内セクション | 還元先WH | 還元内容 |
| --- | --- | --- |
| 躓きポイントと解決策 | wh_entity__zellij_windows_session_observations.md | action / attach の乖離と half-dead runtime 観測 |
| 現在の判定 | wh_entity__zellij_windows_session_observations.md | `list` / `action` / `attach` を同一健全性指標にできない点 |
| 引き継ぎポイント | wh_entity__zellij_windows_session_observations.md | attach health の未解決条件 |
| DP（未決の隔離） | （未還元） | attach timeout ラッパー設計の実装 DP として保持 |
