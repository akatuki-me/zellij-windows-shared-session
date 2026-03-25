[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# IPC パス固定（#4870 対策: ローカル/SSH 間で GetTempPath() が異なる可能性を回避）
# 全 zellij コマンドがこの変数を参照するため、ガード条件より前にセットする。
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'

$script:ZellijPath = Join-Path $HOME '.local\bin\zellij.exe'
$script:LauncherStatePath = Join-Path $env:ZELLIJ_SOCKET_DIR 'launcher_state.json'
$script:LauncherStateLockPath = Join-Path $env:ZELLIJ_SOCKET_DIR 'launcher_state.lock'

# ビルド識別子: 実機で動作しているコードバージョンを確認するための定数。
# 新しいターミナルタブを開くたびに最新のスクリプトが読み込まれるが、
# 既存タブで `zj` を再実行した場合は古い定義が残る可能性がある。
$script:LauncherBuildId = 'watchdog-v1'

# attach のハンドシェイクフェーズを監視する猶予時間（ミリ秒）。
# この期間内に zellij の TUI が確立しなければハング判定の候補になる。
$script:AttachWatchdogTimeoutMs = 15000

# watchdog の probe 区間（2秒）で attach プロセスが消費すべき最小 CPU 時間（ミリ秒）。
# TUI が確立済みならレンダリング・入力処理で継続的に CPU を使うが、
# ハンドシェイクでブロック中のプロセスはデルタ ≈ 0 になる。
$script:AttachWatchdogCpuThresholdMs = 50

# --- ガード条件 ---

# 既に Zellij 内なら何もしない（二重起動防止）
if ($env:ZELLIJ -or $env:ZELLIJ_SESSION_NAME) {
    return
}

# bypass フラグ
if ($env:ZELLIJ_BYPASS -eq '1') {
    return
}

# バイナリ存在チェック
if (-not (Test-Path $script:ZellijPath)) {
    Write-Host ('zellij が {0} に見つかりません。通常の PowerShell を継続します。' -f $script:ZellijPath) -ForegroundColor Yellow
    return
}

# 非対話検出（SCP/SFTP/コマンド実行 保護）
if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
    return
}

if ($Host.Name -ne 'ConsoleHost') {
    # VS Code 統合ターミナル等では別ホスト名になり、ここでスキップされる。
    # 意図しないスキップの切り分け用に 1 行出力する（PoC 期間中）。
    Write-Host ('[zellij launcher] スキップしました: Host={0}' -f $Host.Name) -ForegroundColor DarkYellow
    return
}

# --- セッション操作関数 ---

# 確認入力を正規化する。
# 日本語 UI でも既存運用との互換を保つため、`はい` と `yes` の両方を肯定として扱う。
function Test-ConfirmationInput {
    param(
        [AllowEmptyString()]
        [string]$InputText
    )

    if ($null -eq $InputText) {
        return $false
    }

    return ($InputText.Trim().ToLowerInvariant() -in @('yes','はい'))
}

# runtime 状態コードを UI 表示用の日本語へ寄せる。
# timeout/error をそのまま出さず、利用者が状態を読みやすい説明へ変換する。
function Get-RuntimeStatusLabel {
    param(
        [AllowEmptyString()]
        [string]$Status
    )

    switch ($Status) {
        'success' { return '正常' }
        'empty'   { return 'セッションなし' }
        'timeout' { return 'タイムアウト' }
        'error'   { return 'エラー' }
        default   { return $Status }
    }
}

# zellij の複数行出力を配列へ正規化する。
# list-sessions は改行区切り文字列を返すため、空行除去と trim をここへ集約する。
function Split-ZellijLines {
    param(
        [AllowEmptyString()]
        [string]$Text
    )

    if ([string]::IsNullOrWhiteSpace($Text)) {
        return @()
    }

    return @(
        $Text -split "\r?\n" |
        ForEach-Object { $_.Trim() } |
        Where-Object { $_ }
    )
}

# zellij コマンドをタイムアウト付きで実行する。
# list-sessions や background create のハングでランチャー本体が固まらないようにする。
function Invoke-ZellijWithTimeout {
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,
        [int]$TimeoutMs = 5000
    )

    $tmpOut = [IO.Path]::GetTempFileName()
    $tmpErr = [IO.Path]::GetTempFileName()
    try {
        $proc = Start-Process -FilePath $script:ZellijPath `
            -ArgumentList $Arguments `
            -RedirectStandardOutput $tmpOut `
            -RedirectStandardError $tmpErr `
            -NoNewWindow -PassThru
        $exited = $proc.WaitForExit($TimeoutMs)
        if (-not $exited) {
            # タイムアウト: プロセスを強制終了して $null を返す
            $proc.Kill()
            [void]$proc.WaitForExit(2000)
            return $null
        }
        $output = Get-Content $tmpOut -Raw -ErrorAction SilentlyContinue
        $errorOutput = Get-Content $tmpErr -Raw -ErrorAction SilentlyContinue
        return [PSCustomObject]@{
            Output      = if ($output) { $output } else { '' }
            ErrorOutput = if ($errorOutput) { $errorOutput } else { '' }
            ExitCode    = $proc.ExitCode
        }
    }
    finally {
        Remove-Item $tmpOut, $tmpErr -Force -ErrorAction SilentlyContinue
    }
}

# runtime の session 一覧を状態付きで返す。
# `list-sessions` の empty/timeout/error を区別し、以後の state 判断で握り潰さない。
# SSH 接続時は named pipe ACL を迂回するため、broker 経由で desktop 権限の結果を取得する。
function Get-RuntimeSessionNames {
    param(
        [int]$TimeoutMs = 5000
    )

    # SSH 接続時は broker 経由で list-sessions を実行する。
    # SSH から直接 list-sessions を呼んでも named pipe ACL で session が見えないため。
    if ($env:SSH_CONNECTION) {
        $brokerResult = Request-BrokerListSessions
        return [PSCustomObject]@{
            Status      = $brokerResult.Status
            Sessions    = $brokerResult.Sessions
            ExitCode    = $null
            Output      = ''
            ErrorOutput = ''
        }
    }

    if (-not (Test-Path $script:ZellijPath)) {
        return [PSCustomObject]@{
            Status      = 'error'
            Sessions    = @()
            ExitCode    = $null
            Output      = ''
            ErrorOutput = 'zellij.exe was not found.'
        }
    }

    $invokeResult = Invoke-ZellijWithTimeout -Arguments @('list-sessions','--short','--no-formatting') -TimeoutMs $TimeoutMs
    if ($null -eq $invokeResult) {
        return [PSCustomObject]@{
            Status      = 'timeout'
            Sessions    = @()
            ExitCode    = $null
            Output      = ''
            ErrorOutput = ''
        }
    }

    $combinedText = (($invokeResult.Output, $invokeResult.ErrorOutput) -join "`n").Trim()
    if ($invokeResult.ExitCode -ne 0) {
        if ($combinedText -match 'No active zellij sessions') {
            return [PSCustomObject]@{
                Status      = 'empty'
                Sessions    = @()
                ExitCode    = $invokeResult.ExitCode
                Output      = $invokeResult.Output
                ErrorOutput = $invokeResult.ErrorOutput
            }
        }
        return [PSCustomObject]@{
            Status      = 'error'
            Sessions    = @()
            ExitCode    = $invokeResult.ExitCode
            Output      = $invokeResult.Output
            ErrorOutput = $invokeResult.ErrorOutput
        }
    }

    $sessions = @(Split-ZellijLines -Text $invokeResult.Output)
    return [PSCustomObject]@{
        Status      = if ($sessions.Count -gt 0) { 'success' } else { 'empty' }
        Sessions    = $sessions
        ExitCode    = $invokeResult.ExitCode
        Output      = $invokeResult.Output
        ErrorOutput = $invokeResult.ErrorOutput
    }
}

# launcher が管理する正規セッション state の初期形。
# runtime とズレたときの判定基準を JSON に固定する。
function New-LauncherState {
    return [PSCustomObject]@{
        schema     = 'launcher-state/v1'
        updated_at = [datetime]::UtcNow.ToString('o')
        sessions   = @()
    }
}

# launcher state を読み、missing/ok/malformed を区別して返す。
# 正本が壊れている場合に空扱いで進まず、以後の UI で anomaly として扱えるようにする。
function Read-LauncherState {
    if (-not (Test-Path $script:LauncherStatePath)) {
        return [PSCustomObject]@{
            Status  = 'missing'
            State   = New-LauncherState
            Message = $null
        }
    }

    try {
        $rawState = Get-Content -Path $script:LauncherStatePath -Raw -ErrorAction Stop
        if ([string]::IsNullOrWhiteSpace($rawState)) {
            throw 'launcher_state.json is empty.'
        }
        $parsedState = $rawState | ConvertFrom-Json -Depth 8 -ErrorAction Stop
    }
    catch {
        return [PSCustomObject]@{
            Status  = 'malformed'
            State   = $null
            Message = $_.Exception.Message
        }
    }

    if ($parsedState.schema -ne 'launcher-state/v1' -or $null -eq $parsedState.sessions) {
        return [PSCustomObject]@{
            Status  = 'malformed'
            State   = $null
            Message = 'launcher_state.json has an unsupported schema.'
        }
    }

    $normalizedSessions = @()
    foreach ($session in @($parsedState.sessions)) {
        if ([string]::IsNullOrWhiteSpace([string]$session.name)) {
            return [PSCustomObject]@{
                Status  = 'malformed'
                State   = $null
                Message = 'launcher_state.json contains a session entry without a name.'
            }
        }
        $normalizedSessions += [PSCustomObject]@{
            name       = [string]$session.name
            origin     = if ($session.origin) { [string]$session.origin } else { 'created' }
            created_via = if ($session.created_via) { [string]$session.created_via } else { 'local' }
            managed_at = if ($session.managed_at) { [string]$session.managed_at } else { [datetime]::UtcNow.ToString('o') }
        }
    }

    $state = New-LauncherState
    $state.updated_at = if ($parsedState.updated_at) { [string]$parsedState.updated_at } else { [datetime]::UtcNow.ToString('o') }
    $state.sessions = $normalizedSessions

    return [PSCustomObject]@{
        Status  = 'ok'
        State   = $state
        Message = $null
    }
}

# state を temp -> move で保存する。
# Windows 上で中途半端な JSON を残さないため、temp file → Move-Item -Force で上書きする。
# 同一ドライブの Move-Item -Force は rename 操作であり、十分 atomic。
# [IO.File]::Replace() は PowerShell が $null を空文字列に変換するためパスエラーになる。
function Write-LauncherStateAtomic {
    param(
        [Parameter(Mandatory)]
        [psobject]$State
    )

    $stateDir = Split-Path -Path $script:LauncherStatePath -Parent
    New-Item -ItemType Directory -Path $stateDir -Force | Out-Null

    $State.updated_at = [datetime]::UtcNow.ToString('o')
    $tmpPath = Join-Path $stateDir ('launcher_state.{0}.tmp' -f ([guid]::NewGuid().ToString('N')))
    $json = $State | ConvertTo-Json -Depth 8
    Set-Content -Path $tmpPath -Value $json -Encoding utf8

    Move-Item -Path $tmpPath -Destination $script:LauncherStatePath -Force
}

# launcher state 更新用の排他ロックを取得する。
# lock file の存在ではなく exclusive open 可否を判定基準にするため、stale 回収を持たない。
function Open-LauncherStateLock {
    param(
        [int]$TimeoutMs = 2000
    )

    $lockDir = Split-Path -Path $script:LauncherStateLockPath -Parent
    New-Item -ItemType Directory -Path $lockDir -Force | Out-Null

    $deadline = [datetime]::UtcNow.AddMilliseconds($TimeoutMs)
    while ([datetime]::UtcNow -lt $deadline) {
        try {
            return [IO.FileStream]::new(
                $script:LauncherStateLockPath,
                [IO.FileMode]::OpenOrCreate,
                [IO.FileAccess]::ReadWrite,
                [IO.FileShare]::None
            )
        }
        catch [IO.IOException] {
            Start-Sleep -Milliseconds 100
        }
    }

    return $null
}

# state 更新を lock 付きで実行する共通ラッパー。
# lock 競合時は異常を隠さず warning を返し、後続で foreign/import 導線へ逃がせるようにする。
function Invoke-WithLauncherStateLock {
    param(
        [Parameter(Mandatory)]
        [string]$Operation,
        [Parameter(Mandatory)]
        [scriptblock]$ScriptBlock
    )

    $lockStream = Open-LauncherStateLock
    if ($null -eq $lockStream) {
        Write-Host ('[launcher] 警告: state lock が使用中のため {0} をスキップします。' -f $Operation) -ForegroundColor Yellow
        return [PSCustomObject]@{
            Succeeded = $false
            Reason    = 'lock-timeout'
            State     = $null
        }
    }

    try {
        return & $ScriptBlock
    }
    finally {
        $lockStream.Dispose()
    }
}

# state から管理対象セッションを 1 件取り出す。
# managed/foreign/anomaly の分類で同じ検索を繰り返さないための小さなヘルパー。
function Get-ManagedSessionRecord {
    param(
        [Parameter(Mandatory)]
        [psobject]$State,
        [Parameter(Mandatory)]
        [string]$Name
    )

    return @($State.sessions | Where-Object { $_.name -eq $Name } | Select-Object -First 1)
}

# state に管理対象セッションを追加または更新する。
# create/import/bootstrap の正本更新をここへ集約し、origin/created_via の記録を揃える。
function Add-ManagedSessionRecord {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [Parameter(Mandatory)]
        [string]$Origin,
        [Parameter(Mandatory)]
        [string]$CreatedVia
    )

    return Invoke-WithLauncherStateLock -Operation ('record session "{0}"' -f $Name) -ScriptBlock {
        $stateInfo = Read-LauncherState
        if ($stateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] state file が壊れています: {0}' -f $stateInfo.Message) -ForegroundColor Red
            return [PSCustomObject]@{
                Succeeded = $false
                Reason    = 'malformed'
                State     = $null
            }
        }

        $state = $stateInfo.State
        $existingRecord = Get-ManagedSessionRecord -State $state -Name $Name
        $remaining = @($state.sessions | Where-Object { $_.name -ne $Name })
        $remaining += [PSCustomObject]@{
            name        = $Name
            origin      = if ($existingRecord) { [string]$existingRecord.origin } else { $Origin }
            created_via = if ($existingRecord) { [string]$existingRecord.created_via } else { $CreatedVia }
            managed_at  = [datetime]::UtcNow.ToString('o')
        }
        $state.sessions = $remaining
        Write-LauncherStateAtomic -State $state

        return [PSCustomObject]@{
            Succeeded = $true
            Reason    = 'recorded'
            State     = $state
        }
    }
}

# state から管理対象セッションを取り除く。
# runtime 削除成功後の管理解除と、managed-missing の unmanage を同じ経路に揃える。
function Remove-ManagedSessionRecord {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    return Invoke-WithLauncherStateLock -Operation ('remove session "{0}" from state' -f $Name) -ScriptBlock {
        $stateInfo = Read-LauncherState
        if ($stateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] state file が壊れています: {0}' -f $stateInfo.Message) -ForegroundColor Red
            return [PSCustomObject]@{
                Succeeded = $false
                Reason    = 'malformed'
                State     = $null
            }
        }

        $state = $stateInfo.State
        $beforeCount = @($state.sessions).Count
        $state.sessions = @($state.sessions | Where-Object { $_.name -ne $Name })
        Write-LauncherStateAtomic -State $state

        return [PSCustomObject]@{
            Succeeded = $true
            Reason    = if (@($state.sessions).Count -lt $beforeCount) { 'removed' } else { 'not-found' }
            State     = $state
        }
    }
}

# bootstrap の複数選択入力を名前配列へ変換する。
# 初回導入時に runtime 既存セッションを一括 migrated として登録できるようにする。
function Resolve-MultiSessionSelection {
    param(
        [Parameter(Mandatory)]
        [string[]]$Names,
        [Parameter(Mandatory)]
        [string]$Selection
    )

    $trimmed = $Selection.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        return @()
    }
    if ($trimmed -eq 'all') {
        return @($Names)
    }

    $resolved = [System.Collections.Generic.List[string]]::new()
    foreach ($token in ($trimmed -split '[,\s]+' | Where-Object { $_ })) {
        $index = 0
        if ([int]::TryParse($token, [ref]$index)) {
            if ($index -ge 1 -and $index -le $Names.Count) {
                $candidate = $Names[$index - 1]
                if (-not $resolved.Contains($candidate)) {
                    $resolved.Add($candidate)
                }
            }
        }
        elseif ($Names -contains $token) {
            if (-not $resolved.Contains($token)) {
                $resolved.Add($token)
            }
        }
    }

    return @($resolved)
}

# state 未初期化の初回だけ、既存 runtime セッションを選択式で migrated 登録する。
# 既存運用を壊さず、管理下へ入れたいセッションだけを 1 回で取り込めるようにする。
function Start-LauncherStateBootstrap {
    $stateInfo = Read-LauncherState
    if ($stateInfo.Status -ne 'missing') {
        if ($stateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] state file が壊れています: {0}' -f $stateInfo.Message) -ForegroundColor Red
        }
        return
    }

    $runtimeResult = Get-RuntimeSessionNames
    if ($runtimeResult.Status -notin @('success','empty')) {
        return
    }
    if ($runtimeResult.Sessions.Count -eq 0) {
        return
    }

    Write-Host ''
    Write-Host 'launcher state はまだ初期化されていません。' -ForegroundColor Cyan
    Write-Host '管理対象に取り込みたい既存セッションを選択してください。' -ForegroundColor Cyan
    for ($i = 0; $i -lt $runtimeResult.Sessions.Count; $i++) {
        Write-Host ('  {0}. {1}' -f ($i + 1), $runtimeResult.Sessions[$i])
    }

    $selection = Read-Host '初回取り込み対象 (番号 / 名前 / all / 空欄でスキップ)'
    if ([string]::IsNullOrWhiteSpace($selection)) {
        return
    }

    $selectedNames = @(Resolve-MultiSessionSelection -Names $runtimeResult.Sessions -Selection $selection)
    if ($selectedNames.Count -eq 0) {
        Write-Host '[launcher] 初回取り込みをスキップしました: 有効なセッションが選択されていません。' -ForegroundColor Yellow
        return
    }

    $bootstrapResult = Invoke-WithLauncherStateLock -Operation 'bootstrap launcher state' -ScriptBlock {
        $latestStateInfo = Read-LauncherState
        if ($latestStateInfo.Status -eq 'ok') {
            return [PSCustomObject]@{
                Succeeded = $false
                Reason    = 'already-initialized'
                State     = $latestStateInfo.State
            }
        }
        if ($latestStateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] state file が壊れています: {0}' -f $latestStateInfo.Message) -ForegroundColor Red
            return [PSCustomObject]@{
                Succeeded = $false
                Reason    = 'malformed'
                State     = $null
            }
        }

        $state = $latestStateInfo.State
        foreach ($name in $selectedNames) {
            $state.sessions += [PSCustomObject]@{
                name        = $name
                origin      = 'migrated'
                created_via = 'bootstrap'
                managed_at  = [datetime]::UtcNow.ToString('o')
            }
        }
        Write-LauncherStateAtomic -State $state
        return [PSCustomObject]@{
            Succeeded = $true
            Reason    = 'bootstrapped'
            State     = $state
        }
    }

    if (-not $bootstrapResult.Succeeded -and $bootstrapResult.Reason -eq 'lock-timeout') {
        Write-Host '[launcher] 別の launcher が state を初期化中のため、初回取り込みをスキップしました。' -ForegroundColor Yellow
        return
    }
    if ($bootstrapResult.Succeeded) {
        Write-Host ('[launcher] {0} 件のセッションを managed state に取り込みました。' -f $selectedNames.Count) -ForegroundColor Green
    }
}

function Get-ZellijSessionNames {
    $runtimeResult = Get-RuntimeSessionNames
    if ($runtimeResult.Status -eq 'timeout') {
        # タイムアウト: 呼び出し元には空配列を返すが、ユーザーに警告を出す
        Write-Host '[launcher] 警告: list-sessions が 5 秒以内に応答しませんでした。セッション一覧が不完全な可能性があります。' -ForegroundColor Yellow
        return @()
    }
    if ($runtimeResult.Status -eq 'error') {
        return @()
    }
    return @($runtimeResult.Sessions)
}

function Test-ZellijSessionExists {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $runtimeResult = Get-RuntimeSessionNames
    if ($runtimeResult.Status -in @('success','empty')) {
        return ($runtimeResult.Sessions -contains $Name)
    }
    return $false
}

function Test-BrokerAlive {
    # ブローカー生存判定: PID 存在 + ProcessName pwsh + heartbeat 30 秒以内
    # heartbeat の IO 競合や解析失敗は stale 扱いにする
    param()

    $brokerDir = Join-Path $HOME '.local\share\zellij\broker'
    $pidFile = Join-Path $brokerDir 'broker.pid'
    $heartbeatFile = Join-Path $brokerDir 'broker.heartbeat'

    if (-not (Test-Path $pidFile)) { return $false }
    $brokerPid = Get-Content $pidFile -ErrorAction SilentlyContinue
    if (-not $brokerPid) { return $false }
    $proc = Get-Process -Id $brokerPid -ErrorAction SilentlyContinue
    if (-not $proc -or $proc.ProcessName -ne 'pwsh') { return $false }
    if (-not (Test-Path $heartbeatFile)) { return $false }
    try {
        $raw = [IO.File]::ReadAllText($heartbeatFile)
        $lastBeat = [datetime]::MinValue
        if (-not [datetime]::TryParse($raw, [ref]$lastBeat)) { return $false }
        return (([datetime]::UtcNow - $lastBeat).TotalSeconds -le 30)
    }
    catch {
        return $false
    }
}

# ブローカーの生存を確認し、停止中ならタスクスケジューラ経由で起動を試みる。
# SSH 側ではセッション作成に必須、PC 側では SSH ユーザーのために確認する。
# 起動失敗は呼び出し元に $false で返し、launcher の動作は止めない。
function Ensure-BrokerRunning {
    param(
        [int]$WaitTimeoutMs = 10000
    )

    if (Test-BrokerAlive) {
        return $true
    }

    # タスクスケジューラ経由で起動を試みる
    try {
        Start-ScheduledTask -TaskName 'ZellijSessionBroker' -ErrorAction SilentlyContinue
    }
    catch {
        return $false
    }

    $deadline = [datetime]::UtcNow.AddMilliseconds($WaitTimeoutMs)
    while ([datetime]::UtcNow -lt $deadline) {
        Start-Sleep -Milliseconds 500
        if (Test-BrokerAlive) {
            return $true
        }
    }
    return $false
}

# broker にリクエストを送信し、レスポンスを待つ共通基盤。
# 各コマンド関数はこれを呼び、レスポンス文字列を自前で解析する。
function Send-BrokerRequest {
    param(
        [Parameter(Mandatory)]
        [string]$Command,
        [int]$TimeoutMs = 10000
    )

    $brokerDir = Join-Path $HOME '.local\share\zellij\broker'
    $requestFile = Join-Path $brokerDir 'create-request.txt'
    $responseFile = Join-Path $brokerDir 'create-response.txt'

    # ブローカー生存チェック → 不在なら自動起動
    if (-not (Ensure-BrokerRunning)) {
        return [PSCustomObject]@{ Status = 'broker-unavailable'; Response = '' }
    }

    # 古いレスポンスを削除
    if (Test-Path $responseFile) { Remove-Item $responseFile -Force }

    # リクエスト送信
    Set-Content -Path $requestFile -Value $Command

    # レスポンス待機
    $waited = 0
    while (-not (Test-Path $responseFile) -and $waited -lt $TimeoutMs) {
        Start-Sleep -Milliseconds 200
        $waited += 200
    }

    if (-not (Test-Path $responseFile)) {
        return [PSCustomObject]@{ Status = 'timeout'; Response = '' }
    }

    $response = (Get-Content $responseFile -First 1).Trim()
    Remove-Item $responseFile -Force

    if ($response.StartsWith('OK:')) {
        return [PSCustomObject]@{ Status = 'ok'; Response = $response.Substring(3) }
    }
    elseif ($response.StartsWith('ERROR:')) {
        return [PSCustomObject]@{ Status = 'error'; Response = $response.Substring(6) }
    }
    else {
        return [PSCustomObject]@{ Status = 'unknown'; Response = $response }
    }
}

# broker 経由でセッション一覧を取得する（SSH 用）。
# named pipe ACL を迂回し、デスクトップ権限の list-sessions 結果を返す。
function Request-BrokerListSessions {
    $result = Send-BrokerRequest -Command 'list'

    if ($result.Status -eq 'broker-unavailable') {
        Write-Host '[launcher] Broker を起動できません。セッション一覧を取得できません。' -ForegroundColor Red
        return [PSCustomObject]@{
            Status   = 'error'
            Sessions = @()
        }
    }
    if ($result.Status -eq 'timeout') {
        Write-Host '[launcher] Broker が応答しませんでした。' -ForegroundColor Red
        return [PSCustomObject]@{
            Status   = 'timeout'
            Sessions = @()
        }
    }
    if ($result.Status -ne 'ok') {
        Write-Host ('[launcher] Broker エラー: {0}' -f $result.Response) -ForegroundColor Red
        return [PSCustomObject]@{
            Status   = 'error'
            Sessions = @()
        }
    }

    # Response = "list:<csv>" — list: プレフィックスの後にカンマ区切りのセッション名
    $csv = ''
    if ($result.Response.StartsWith('list:')) {
        $csv = $result.Response.Substring(5)
    }
    $sessions = @()
    if ($csv) {
        $sessions = @($csv -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }

    return [PSCustomObject]@{
        Status   = if ($sessions.Count -gt 0) { 'success' } else { 'empty' }
        Sessions = $sessions
    }
}

function Request-BrokerCreateSession {
    # SSH 経由で新規セッションを作る場合、ブローカー経由でデスクトップ権限で作成する。
    # デスクトップ権限で作成された named pipe はどちらのログオンセッションからも attach 可能。
    # 既にセッションが存在する場合も OK（冪等）。
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $result = Send-BrokerRequest -Command ('create {0}' -f $Name)

    if ($result.Status -eq 'broker-unavailable') {
        Write-Host 'Broker を起動できませんでした。PC 側からセッションを作成してください。' -ForegroundColor Red
        return $false
    }
    if ($result.Status -eq 'timeout') {
        Write-Host 'Broker が 10 秒以内に応答しませんでした。' -ForegroundColor Red
        return $false
    }
    if ($result.Status -ne 'ok') {
        Write-Host ('Broker エラー: {0}' -f $result.Response) -ForegroundColor Red
        return $false
    }

    # Response = "create:<name>" or "exists:<name>"
    return $true
}

# 対話 attach を担当する。
# attach 自体は foreground 動作なのでタイムアウトで包まず、
# 事前に非対話 action で session 応答性だけ確認してから成功可否を返す。
function Test-ZellijSessionResponsive {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [int]$TimeoutMs = 3000
    )

    $invokeResult = Invoke-ZellijWithTimeout -Arguments @('--session', $Name, 'action', 'query-tab-names') -TimeoutMs $TimeoutMs
    if ($null -eq $invokeResult) {
        return [PSCustomObject]@{
            Status      = 'timeout'
            Output      = ''
            ErrorOutput = ''
            ExitCode    = $null
        }
    }

    if ($invokeResult.ExitCode -ne 0) {
        return [PSCustomObject]@{
            Status      = 'error'
            Output      = $invokeResult.Output
            ErrorOutput = $invokeResult.ErrorOutput
            ExitCode    = $invokeResult.ExitCode
        }
    }

    return [PSCustomObject]@{
        Status      = 'responsive'
        Output      = $invokeResult.Output
        ErrorOutput = $invokeResult.ErrorOutput
        ExitCode    = $invokeResult.ExitCode
    }
}

# foreground attach をタイムアウト付き watchdog で実行する。
# ConPTY を保持したまま attach を開始し、ハンドシェイクが完了しなければ自動で中断する。
#
# 判定ロジック:
#   1. Start-Process -NoNewWindow -PassThru で zellij attach を起動（ConPTY 継承、PID 取得可）
#   2. WaitForExit($HandshakeTimeoutMs) でハンドシェイクフェーズを待つ
#   3. タイムアウト後、2秒間の CPU 変化量（デルタ）を計測:
#      - デルタが閾値未満 → ソケット read でブロック中と判断し kill（半死状態）
#      - デルタが閾値以上 → TUI 確立済みとみなし、以後は無制限で WaitForExit()
#
# 制約:
#   - ユーザーが zellij に接続して HandshakeTimeoutMs 以内に detach した場合は
#     正常終了として扱われる（CPU チェックに進まない）
#   - CPU デルタ閾値はヒューリスティクスであり、極端に低負荷な環境では誤判定の可能性がある
function Invoke-ZellijAttachWithWatchdog {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [int]$HandshakeTimeoutMs = $script:AttachWatchdogTimeoutMs,
        [int]$CpuThresholdMs = $script:AttachWatchdogCpuThresholdMs
    )

    # Start-Process -NoNewWindow: 現在のコンソールハンドルを継承して子プロセスを起動。
    # -PassThru: Process オブジェクトを返すため PID と CPU 計測が可能。
    # stdin/stdout/stderr をリダイレクトしないため ConPTY が保持される。
    $proc = $null
    try {
        $proc = Start-Process -FilePath $script:ZellijPath `
            -ArgumentList @('attach', $Name) `
            -NoNewWindow -PassThru
    }
    catch {
        return [PSCustomObject]@{
            Status   = 'start-failed'
            ExitCode = $null
            Message  = $_.Exception.Message
        }
    }

    if (-not $proc) {
        return [PSCustomObject]@{
            Status   = 'start-failed'
            ExitCode = $null
            Message  = 'Start-Process が Process オブジェクトを返しませんでした。'
        }
    }

    # Phase 1: ハンドシェイク猶予期間
    # この間 PowerShell スレッドは WaitForExit でブロックされ stdin を読まないため、
    # zellij が排他的にコンソール入力を受け取れる。
    $exited = $proc.WaitForExit($HandshakeTimeoutMs)

    if ($exited) {
        # ハンドシェイク期間内にプロセスが終了（正常 detach、エラー、いずれも）
        return [PSCustomObject]@{
            Status   = 'completed'
            ExitCode = $proc.ExitCode
            Message  = ''
        }
    }

    # Phase 2: タイムアウト — プロセスがまだ生存している
    # CPU 総量ではなく短区間の CPU 変化量（デルタ）で判定する。
    # 理由: プロセス起動時の初期ロード（DLL 読み込み等）で CPU 総量が閾値を超えるが、
    #        ハングしたプロセスはその後 CPU を消費しない。
    #        TUI が確立済みならレンダリング・入力処理で継続的に CPU を使う。
    $cpuBefore = 0
    $cpuAfter = 0
    $probeMs = 2000
    try {
        $proc.Refresh()
        $cpuBefore = $proc.TotalProcessorTime.TotalMilliseconds
        Start-Sleep -Milliseconds $probeMs
        # probe 中にプロセスが終了した場合は正常扱い
        if ($proc.HasExited) {
            return [PSCustomObject]@{
                Status   = 'completed'
                ExitCode = $proc.ExitCode
                Message  = ''
            }
        }
        $proc.Refresh()
        $cpuAfter = $proc.TotalProcessorTime.TotalMilliseconds
    }
    catch {
        # TotalProcessorTime が取得できない場合は安全側に倒して kill しない
        $cpuAfter = [int]::MaxValue
        $cpuBefore = 0
    }

    $cpuDelta = $cpuAfter - $cpuBefore

    if ($cpuDelta -ge $CpuThresholdMs) {
        # probe 区間で CPU を消費している → TUI 確立済みとみなし、以後は無制限で待機
        $proc.WaitForExit()
        return [PSCustomObject]@{
            Status   = 'completed'
            ExitCode = $proc.ExitCode
            Message  = ''
        }
    }

    # probe 区間の CPU デルタが閾値未満 → ハンドシェイクでブロック中（半死状態）と判定
    try {
        $proc.Kill()
        [void]$proc.WaitForExit(3000)
    }
    catch {
        # kill 失敗は無視（プロセスが既に終了した可能性）
    }

    return [PSCustomObject]@{
        Status   = 'attach-timeout'
        ExitCode = $null
        Message  = ('attach プロセス (PID {0}) は {1}+{2}s 後に CPU デルタ {3:F0}ms（閾値 {4}ms 未満）のため強制停止しました。' -f $proc.Id, [int]($HandshakeTimeoutMs / 1000), [int]($probeMs / 1000), $cpuDelta, $CpuThresholdMs)
    }
}

function Attach-ZellijSession {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [switch]$AllowEmergencyReset,
        [scriptblock]$RetryScript,
        [switch]$RecoveryAttempted
    )

    $healthResult = Test-ZellijSessionResponsive -Name $Name
    if ($healthResult.Status -eq 'timeout') {
        if ($AllowEmergencyReset -and -not $RecoveryAttempted -and $RetryScript) {
            $reason = ('"{0}" は runtime に見えますが、attach 前 health check がタイムアウトしました。' -f $Name)
            if (Invoke-ZellijEmergencyReset -Reason $reason -Name $Name) {
                return (& $RetryScript)
            }
        }

        if ($AllowEmergencyReset -and $RecoveryAttempted) {
            Write-Host ('[launcher] attach 異常: "{0}" は緊急復旧後も attach 前 health check がタイムアウトしました。' -f $Name) -ForegroundColor Red
        }
        else {
            Write-Host ('[launcher] 警告: "{0}" は runtime に見えますが応答しません。attach を中止します。' -f $Name) -ForegroundColor Yellow
            Write-Host '[launcher] [r] repair か zellij runtime cleanup を検討してください。' -ForegroundColor Yellow
        }
        return $false
    }

    if ($healthResult.Status -eq 'error') {
        $details = (($healthResult.Output, $healthResult.ErrorOutput) -join ' ').Trim()
        if ($details) {
            Write-Host ('[launcher] 警告: "{0}" の attach 前 health check がエラーを返しました: {1}' -f $Name, $details) -ForegroundColor Yellow
        }
        else {
            Write-Host ('[launcher] 警告: "{0}" の attach 前 health check がエラーを返しました。' -f $Name) -ForegroundColor Yellow
        }
        return $false
    }

    # attach を watchdog 付きで実行。
    # health check（action query-tab-names）が通過しても、attach プロトコル自体が
    # ハングする半死状態が zellij v0.44.0 Windows で観測されている。
    # watchdog はハンドシェイクフェーズを CPU 消費量で監視し、ブロック検出時に自動中断する。
    $watchdogResult = Invoke-ZellijAttachWithWatchdog -Name $Name

    if ($watchdogResult.Status -eq 'attach-timeout') {
        # health check は通過したが attach プロトコルがハング — 半死状態
        Write-Host ('[launcher] {0}' -f $watchdogResult.Message) -ForegroundColor DarkYellow
        if ($AllowEmergencyReset -and -not $RecoveryAttempted -and $RetryScript) {
            $reason = ('"{0}" は health check に応答しましたが、attach が確立できませんでした（半死状態の可能性）。' -f $Name)
            if (Invoke-ZellijEmergencyReset -Reason $reason -Name $Name) {
                return (& $RetryScript)
            }
        }

        if ($AllowEmergencyReset -and $RecoveryAttempted) {
            Write-Host ('[launcher] attach 異常: "{0}" は緊急復旧後も attach を確立できませんでした。' -f $Name) -ForegroundColor Red
        }
        else {
            Write-Host ('[launcher] 警告: "{0}" への attach がタイムアウトしました。' -f $Name) -ForegroundColor Yellow
            Write-Host '[launcher] [r] repair か zellij runtime cleanup を検討してください。' -ForegroundColor Yellow
        }
        return $false
    }

    if ($watchdogResult.Status -eq 'start-failed') {
        Write-Host ('[launcher] attach 起動失敗: {0}' -f $watchdogResult.Message) -ForegroundColor Red
        return $false
    }

    # Status='completed': 正常終了（detach/セッション終了）またはエラー
    if ($watchdogResult.ExitCode -and $watchdogResult.ExitCode -ne 0) {
        return $false
    }
    return $true
}

# create/recreate 後に対象セッションが runtime へ現れるかを短時間だけ待つ。
# 健全系の遅延を増やしすぎないよう、即時 1 回 + 500ms 間隔の追加確認 3 回だけを行う。
function Wait-ForRuntimeSessionVisibility {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [int]$RetryDelayMs = 500,
        [int]$AdditionalAttempts = 3
    )

    $lastRuntimeResult = $null
    $totalAttempts = $AdditionalAttempts + 1
    for ($attempt = 1; $attempt -le $totalAttempts; $attempt++) {
        $lastRuntimeResult = Get-RuntimeSessionNames
        if ($lastRuntimeResult.Status -eq 'success' -and $lastRuntimeResult.Sessions -contains $Name) {
            return [PSCustomObject]@{
                Status      = 'visible'
                SeenSession = $true
                Attempts    = $attempt
                Runtime     = $lastRuntimeResult
            }
        }
        if ($lastRuntimeResult.Status -eq 'timeout') {
            return [PSCustomObject]@{
                Status      = 'runtime-timeout'
                SeenSession = $false
                Attempts    = $attempt
                Runtime     = $lastRuntimeResult
            }
        }
        if ($lastRuntimeResult.Status -eq 'error') {
            return [PSCustomObject]@{
                Status      = 'runtime-error'
                SeenSession = $false
                Attempts    = $attempt
                Runtime     = $lastRuntimeResult
            }
        }
        if ($attempt -lt $totalAttempts) {
            Start-Sleep -Milliseconds $RetryDelayMs
        }
    }

    return [PSCustomObject]@{
        Status      = 'mismatch'
        SeenSession = $false
        Attempts    = $totalAttempts
        Runtime     = $lastRuntimeResult
    }
}

# 現在の zellij runtime を 0 に戻す緊急復旧を行う。
# launcher state は保持し、managed セッションは caller 側の 1 回だけの再試行で戻す前提にする。
function Invoke-ZellijEmergencyReset {
    param(
        [Parameter(Mandatory)]
        [string]$Reason,
        [AllowEmptyString()]
        [string]$Name = ''
    )

    $zellijProcesses = @(Get-Process -Name zellij -ErrorAction SilentlyContinue)
    if ($zellijProcesses.Count -eq 0) {
        Write-Host '[launcher] zellij runtime が見つからないため、緊急復旧は不要です。' -ForegroundColor Yellow
        return $false
    }

    Write-Host ''
    Write-Host '[launcher] 緊急復旧が必要です。' -ForegroundColor Yellow
    Write-Host ('  理由: {0}' -f $Reason) -ForegroundColor Yellow
    if (-not [string]::IsNullOrWhiteSpace($Name)) {
        Write-Host ('  対象セッション: {0}' -f $Name) -ForegroundColor Yellow
    }
    Write-Host '  現在の runtime セッションはすべて失われます。' -ForegroundColor Yellow
    Write-Host '  launcher state は保持され、managed セッションは再試行で再構築します。' -ForegroundColor Yellow

    $confirm = Read-Host 'zellij runtime を全停止して復旧しますか？ (はい / yes で確定)'
    if (-not (Test-ConfirmationInput -InputText $confirm)) {
        Write-Host '[launcher] 緊急復旧をキャンセルしました。' -ForegroundColor Yellow
        return $false
    }

    $stopFailed = $false
    foreach ($proc in $zellijProcesses) {
        try {
            Stop-Process -Id $proc.Id -Force -ErrorAction Stop
        }
        catch {
            $stopFailed = $true
            Write-Host ('[launcher] PID {0} の停止に失敗しました: {1}' -f $proc.Id, $_.Exception.Message) -ForegroundColor Red
        }
    }
    if ($stopFailed) {
        Write-Host '[launcher] zellij runtime の停止に失敗したため、自動再試行は行いません。' -ForegroundColor Red
        return $false
    }

    $contractDir = Join-Path $env:ZELLIJ_SOCKET_DIR 'contract_version_1'
    if (Test-Path $contractDir) {
        Get-ChildItem -Path $contractDir -File -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }

    Write-Host '[launcher] zellij runtime を停止しました。処理を 1 回だけ再試行します。' -ForegroundColor Green

    # emergency reset で zellij プロセスを全停止した後、ブローカーの生存を確認する。
    # ブローカー自体は pwsh.exe なので直接の kill 対象にはならないが、
    # runtime 破壊の影響でブローカーが不安定化している可能性がある。
    if (-not (Test-BrokerAlive)) {
        Write-Host '[launcher] Broker が停止しています。再起動を試みます...' -ForegroundColor Yellow
        if (Ensure-BrokerRunning -WaitTimeoutMs 5000) {
            Write-Host '[launcher] Broker を再起動しました。' -ForegroundColor Green
        }
        else {
            Write-Host '[launcher] Broker を再起動できませんでした。SSH からのセッション作成に影響します。' -ForegroundColor Yellow
        }
    }

    return $true
}

# runtime へ新規セッションを作成する。
# local は create-background、SSH は broker を使い、作成経路を foreground attach から切り離す。
function Start-ZellijRuntimeCreate {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    if ($env:SSH_CONNECTION) {
        $created = Request-BrokerCreateSession -Name $Name
        return [PSCustomObject]@{
            Succeeded = [bool]$created
            Reason    = if ($created) { 'created-via-broker' } else { 'broker-failed' }
        }
    }

    $invokeResult = Invoke-ZellijWithTimeout -Arguments @('attach','--create-background',$Name) -TimeoutMs 10000
    if ($null -eq $invokeResult) {
        Write-Host ('[launcher] "{0}" の作成がタイムアウトしました。' -f $Name) -ForegroundColor Red
        return [PSCustomObject]@{
            Succeeded = $false
            Reason    = 'create-timeout'
        }
    }
    if ($invokeResult.ExitCode -ne 0) {
        $details = (($invokeResult.Output, $invokeResult.ErrorOutput) -join ' ').Trim()
        if ($details) {
            Write-Host ('[launcher] "{0}" の作成に失敗しました: {1}' -f $Name, $details) -ForegroundColor Red
        }
        else {
            Write-Host ('[launcher] "{0}" の作成に失敗しました。終了コード: {1}' -f $Name, $invokeResult.ExitCode) -ForegroundColor Red
        }
        return [PSCustomObject]@{
            Succeeded = $false
            Reason    = 'create-error'
        }
    }

    return [PSCustomObject]@{
        Succeeded = $true
        Reason    = 'created-local'
    }
}

# create 後に verify -> state write -> attach をまとめて行う。
# verify が degraded でも利用開始は止めず、正本更新だけを保留して foreign/import 導線で回収する。
function Start-ManagedCreateAndAttach {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [switch]$RecoveryAttempted
    )

    $createResult = Start-ZellijRuntimeCreate -Name $Name
    if (-not $createResult.Succeeded) {
        return $false
    }

    $createdVia = if ($env:SSH_CONNECTION) { 'ssh-broker' } else { 'local' }
    $visibilityResult = Wait-ForRuntimeSessionVisibility -Name $Name

    if ($visibilityResult.Status -eq 'visible') {
        $stateResult = Add-ManagedSessionRecord -Name $Name -Origin 'created' -CreatedVia $createdVia
        if (-not $stateResult.Succeeded) {
            Write-Host ('[launcher] 警告: セッション "{0}" は作成されましたが、state への記録に失敗しました。次回は foreign として表示されます。' -f $Name) -ForegroundColor Yellow
        }
        $retryScript = { Start-ManagedCreateAndAttach -Name $Name -RecoveryAttempted }.GetNewClosure()
        return (Attach-ZellijSession -Name $Name -AllowEmergencyReset -RecoveryAttempted:$RecoveryAttempted -RetryScript $retryScript)
    }

    if ($visibilityResult.Status -in @('mismatch','runtime-timeout')) {
        if ($RecoveryAttempted) {
            Write-Host ('[launcher] 作成異常: "{0}" は緊急復旧後も runtime に現れませんでした。' -f $Name) -ForegroundColor Red
            return $false
        }

        $reason = if ($visibilityResult.Status -eq 'runtime-timeout') {
            ('"{0}" の作成後に runtime verify がタイムアウトしました。' -f $Name)
        }
        else {
            ('"{0}" は作成成功に見えましたが、runtime に現れません。' -f $Name)
        }

        if (-not (Invoke-ZellijEmergencyReset -Reason $reason -Name $Name)) {
            return $false
        }
        return (Start-ManagedCreateAndAttach -Name $Name -RecoveryAttempted)
    }

    if ($visibilityResult.Status -eq 'runtime-error') {
        $details = (($visibilityResult.Runtime.Output, $visibilityResult.Runtime.ErrorOutput) -join ' ').Trim()
        if ($details) {
            Write-Host ('[launcher] 警告: "{0}" の runtime verify がエラーを返しました: {1}' -f $Name, $details) -ForegroundColor Yellow
        }
        else {
            Write-Host ('[launcher] 警告: "{0}" の runtime verify がエラーを返しました。' -f $Name) -ForegroundColor Yellow
        }
        return $false
    }

    Write-Host ('[launcher] 作成異常: "{0}" を作成したはずですが、runtime から見つかりませんでした。' -f $Name) -ForegroundColor Red
    return $false
}

# デフォルトセッションを開く。
# runtime が正常なら存在確認後に attach/create を選び、degraded 時は managed 優先で直接 attach を試す。
function Open-DefaultSession {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $runtimeResult = Get-RuntimeSessionNames
    $stateInfo = Read-LauncherState
    $managedRecord = $null
    if ($stateInfo.Status -eq 'ok') {
        $managedRecord = Get-ManagedSessionRecord -State $stateInfo.State -Name $Name
    }
    elseif ($stateInfo.Status -eq 'malformed') {
        Write-Host ('[launcher] state file が壊れています: {0}' -f $stateInfo.Message) -ForegroundColor Red
    }

    if ($runtimeResult.Status -in @('success','empty')) {
        if ($runtimeResult.Sessions -contains $Name) {
            if ($managedRecord) {
                $retryScript = { Start-ManagedCreateAndAttach -Name $Name -RecoveryAttempted }.GetNewClosure()
                return (Attach-ZellijSession -Name $Name -AllowEmergencyReset -RetryScript $retryScript)
            }
            return (Attach-ZellijSession -Name $Name)
        }
        return (Start-ManagedCreateAndAttach -Name $Name)
    }

    if ($managedRecord) {
        Write-Host ('[launcher] 警告: runtime 状態が不明なため、managed の既定セッション "{0}" へ直接 attach を試みます。' -f $Name) -ForegroundColor Yellow
        $retryScript = { Start-ManagedCreateAndAttach -Name $Name -RecoveryAttempted }.GetNewClosure()
        return (Attach-ZellijSession -Name $Name -AllowEmergencyReset -RetryScript $retryScript)
    }

    Write-Host ('[launcher] 警告: runtime 状態が不明なため、既定セッション "{0}" へ直接 attach を試みます。' -f $Name) -ForegroundColor Yellow
    if (Attach-ZellijSession -Name $Name) {
        return $true
    }
    Write-Host '[launcher] runtime 状態が不明なため、既定セッションへ attach できませんでした。' -ForegroundColor Red
    return $false
}

# state と runtime を突き合わせ、managed/foreign/anomaly の一覧を作る。
# 以後の existing/delete/repair が同じ分類規則を使えるようにする。
function Get-SessionInventory {
    $stateInfo = Read-LauncherState
    $runtimeResult = Get-RuntimeSessionNames

    $managedRecords = @()
    if ($stateInfo.Status -eq 'ok') {
        $managedRecords = @($stateInfo.State.sessions)
    }

    $managedNames = @($managedRecords | ForEach-Object { $_.name })
    $managedPresent = @()
    $managedMissing = @()
    $managedUnknown = @()
    $foreignSessions = @()

    if ($runtimeResult.Status -in @('success','empty')) {
        foreach ($record in $managedRecords) {
            if ($runtimeResult.Sessions -contains $record.name) {
                $managedPresent += $record
            }
            else {
                $managedMissing += $record
            }
        }
        $foreignSessions = @($runtimeResult.Sessions | Where-Object { $_ -notin $managedNames })
    }
    else {
        $managedUnknown = $managedRecords
    }

    return [PSCustomObject]@{
        StateInfo       = $stateInfo
        Runtime         = $runtimeResult
        ManagedPresent  = $managedPresent
        ManagedMissing  = $managedMissing
        ManagedUnknown  = $managedUnknown
        ForeignSessions = $foreignSessions
    }
}

# 非対話系の zellij 管理コマンドを実行する。
# delete/kill は foreground attach ではないため、タイムアウトで固めず結果だけを呼び出し元へ返す。
function Invoke-ZellijControlCommand {
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,
        [Parameter(Mandatory)]
        [string]$Description,
        [int]$TimeoutMs = 10000
    )

    $invokeResult = Invoke-ZellijWithTimeout -Arguments $Arguments -TimeoutMs $TimeoutMs
    if ($null -eq $invokeResult) {
        Write-Host ('[launcher] {0} がタイムアウトしました。' -f $Description) -ForegroundColor Yellow
        return [PSCustomObject]@{
            Succeeded = $false
            Reason    = 'timeout'
        }
    }
    if ($invokeResult.ExitCode -ne 0) {
        $details = (($invokeResult.Output, $invokeResult.ErrorOutput) -join ' ').Trim()
        if ($details) {
            Write-Host ('[launcher] {0} がエラーを返しました: {1}' -f $Description, $details) -ForegroundColor Yellow
        }
        return [PSCustomObject]@{
            Succeeded = $false
            Reason    = 'error'
        }
    }

    return [PSCustomObject]@{
        Succeeded = $true
        Reason    = 'ok'
    }
}

# managed-missing セッションの runtime 復元を行う。
# state は維持したまま recreate し、verify が degraded でも attach 優先で戻せるようにする。
function Restore-ManagedSessionAndAttach {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [switch]$RecoveryAttempted
    )

    $createResult = Start-ZellijRuntimeCreate -Name $Name
    if (-not $createResult.Succeeded) {
        return $false
    }

    $visibilityResult = Wait-ForRuntimeSessionVisibility -Name $Name
    if ($visibilityResult.Status -eq 'visible') {
        $retryScript = { Restore-ManagedSessionAndAttach -Name $Name -RecoveryAttempted }.GetNewClosure()
        return (Attach-ZellijSession -Name $Name -AllowEmergencyReset -RecoveryAttempted:$RecoveryAttempted -RetryScript $retryScript)
    }
    if ($visibilityResult.Status -in @('mismatch','runtime-timeout')) {
        if ($RecoveryAttempted) {
            Write-Host ('[launcher] 再作成異常: "{0}" は緊急復旧後も runtime に現れませんでした。' -f $Name) -ForegroundColor Red
            return $false
        }

        $reason = if ($visibilityResult.Status -eq 'runtime-timeout') {
            ('"{0}" の再作成後に runtime verify がタイムアウトしました。' -f $Name)
        }
        else {
            ('"{0}" は再作成成功に見えましたが、runtime に現れません。' -f $Name)
        }

        if (-not (Invoke-ZellijEmergencyReset -Reason $reason -Name $Name)) {
            return $false
        }
        return (Restore-ManagedSessionAndAttach -Name $Name -RecoveryAttempted)
    }
    if ($visibilityResult.Status -eq 'runtime-error') {
        $details = (($visibilityResult.Runtime.Output, $visibilityResult.Runtime.ErrorOutput) -join ' ').Trim()
        if ($details) {
            Write-Host ('[launcher] 警告: "{0}" の runtime verify がエラーを返しました: {1}' -f $Name, $details) -ForegroundColor Yellow
        }
        else {
            Write-Host ('[launcher] 警告: "{0}" の runtime verify がエラーを返しました。' -f $Name) -ForegroundColor Yellow
        }
        return $false
    }

    Write-Host ('[launcher] 再作成異常: "{0}" を再作成しましたが、runtime から見つかりませんでした。' -f $Name) -ForegroundColor Red
    return $false
}

# foreign セッションを launcher state へ取り込み、そのまま attach する。
# state 記録に失敗しても利用開始は止めず、次回も foreign として扱えるようにする。
function Import-ForeignSessionAndAttach {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $confirm = Read-Host ('"{0}" を launcher state に取り込んで attach しますか？ (はい / yes で確定)' -f $Name)
    if (-not (Test-ConfirmationInput -InputText $confirm)) {
        return $false
    }

    $stateResult = Add-ManagedSessionRecord -Name $Name -Origin 'imported' -CreatedVia 'import'
    if (-not $stateResult.Succeeded) {
        Write-Host ('[launcher] 警告: "{0}" は state 登録なしで attach されます。' -f $Name) -ForegroundColor Yellow
    }

    $retryScript = { Restore-ManagedSessionAndAttach -Name $Name -RecoveryAttempted }.GetNewClosure()
    return (Attach-ZellijSession -Name $Name -AllowEmergencyReset -RetryScript $retryScript)
}

# managed-missing セッションの選択時に recreate/unmanage/cancel を処理する。
# 正本に存在するはずのセッションを、runtime 復元するか state から外すかを明示的に選ばせる。
function Resolve-ManagedMissingSession {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    while ($true) {
        Write-Host ''
        Write-Host ('managed セッション "{0}" が runtime から見つかりません。' -f $Name) -ForegroundColor Yellow
        Write-Host '  [r] runtime セッションを再作成'
        Write-Host '  [u] launcher state から管理解除'
        Write-Host '  [Enter] キャンセル'
        $choice = Read-Host '選択'

        if ([string]::IsNullOrWhiteSpace($choice)) {
            return $false
        }

        switch ($choice.Trim().ToLowerInvariant()) {
            'r' { return (Restore-ManagedSessionAndAttach -Name $Name) }
            'u' {
                $confirm = Read-Host ('"{0}" を launcher state からのみ削除しますか？ (はい / yes で確定)' -f $Name)
                if (-not (Test-ConfirmationInput -InputText $confirm)) {
                    return $false
                }
                $stateResult = Remove-ManagedSessionRecord -Name $Name
                if ($stateResult.Succeeded) {
                    Write-Host ('[launcher] "{0}" を launcher state から削除しました。' -f $Name) -ForegroundColor Green
                }
                return $false
            }
            default { Write-Host '不明な選択です。' -ForegroundColor Yellow }
        }
    }
}

# existing メニュー全体を処理する。
# runtime 正常時は managed/foreign/anomaly を出し分け、runtime degraded 時は managed/status unknown のみを扱う。
function Select-ExistingSession {
    while ($true) {
        $inventory = Get-SessionInventory
        if ($inventory.StateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] state file が壊れています: {0}' -f $inventory.StateInfo.Message) -ForegroundColor Red
        }

        Write-Host ''
        Write-Host '既存セッション:' -ForegroundColor Cyan

        $entries = [System.Collections.Generic.List[PSCustomObject]]::new()
        if ($inventory.Runtime.Status -in @('success','empty')) {
            if ($inventory.ManagedPresent.Count -gt 0) {
                Write-Host '管理対象:' -ForegroundColor Green
                foreach ($record in $inventory.ManagedPresent) {
                    $entries.Add([PSCustomObject]@{ Name = $record.name; Kind = 'managed-present' })
                    Write-Host ('  {0}. [管理] {1}' -f $entries.Count, $record.name)
                }
            }

            if ($inventory.ForeignSessions.Count -gt 0) {
                Write-Host '未管理:' -ForegroundColor DarkYellow
                foreach ($name in $inventory.ForeignSessions) {
                    $entries.Add([PSCustomObject]@{ Name = $name; Kind = 'foreign' })
                    Write-Host ('  {0}. [外部] {1}' -f $entries.Count, $name)
                }
            }

            if ($inventory.ManagedMissing.Count -gt 0) {
                Write-Host '異常:' -ForegroundColor Yellow
                foreach ($record in $inventory.ManagedMissing) {
                    $entries.Add([PSCustomObject]@{ Name = $record.name; Kind = 'managed-missing' })
                    Write-Host ('  {0}. [異常] {1} (管理対象だが runtime になし)' -f $entries.Count, $record.name)
                }
            }
        }
        else {
            Write-Host ('[launcher] 警告: runtime セッションを確認できませんでした ({0})。' -f (Get-RuntimeStatusLabel -Status $inventory.Runtime.Status)) -ForegroundColor Yellow
            if ($inventory.ManagedUnknown.Count -gt 0) {
                foreach ($record in $inventory.ManagedUnknown) {
                    $entries.Add([PSCustomObject]@{ Name = $record.name; Kind = 'managed-unknown' })
                    Write-Host ('  {0}. [管理 / 状態不明] {1}' -f $entries.Count, $record.name)
                }
            }
            Write-Host '  runtime が復旧するまで、外部セッションは一覧表示できません。' -ForegroundColor DarkYellow
        }

        if ($entries.Count -eq 0) {
            Write-Host '選択可能なセッションが見つかりません。' -ForegroundColor Yellow
            return $false
        }

        $selection = Read-Host 'セッション番号または名前を選択 (空欄でキャンセル)'
        if ([string]::IsNullOrWhiteSpace($selection)) {
            return $false
        }

        $selectedEntry = $null
        $index = 0
        if ([int]::TryParse($selection, [ref]$index)) {
            if ($index -ge 1 -and $index -le $entries.Count) {
                $selectedEntry = $entries[$index - 1]
            }
        }
        else {
            $selectedEntry = @($entries | Where-Object { $_.Name -eq $selection } | Select-Object -First 1)
        }

        if (-not $selectedEntry) {
            Write-Host '無効なセッション選択です。' -ForegroundColor Yellow
            continue
        }

        switch ($selectedEntry.Kind) {
            'managed-present' {
                $retryScript = { Restore-ManagedSessionAndAttach -Name $selectedEntry.Name -RecoveryAttempted }.GetNewClosure()
                return (Attach-ZellijSession -Name $selectedEntry.Name -AllowEmergencyReset -RetryScript $retryScript)
            }
            'foreign' { return (Import-ForeignSessionAndAttach -Name $selectedEntry.Name) }
            'managed-missing' { return (Resolve-ManagedMissingSession -Name $selectedEntry.Name) }
            'managed-unknown' {
                Write-Host ('[launcher] 警告: runtime 状態が不明なため、"{0}" へ直接 attach を試みます。' -f $selectedEntry.Name) -ForegroundColor Yellow
                $retryScript = { Restore-ManagedSessionAndAttach -Name $selectedEntry.Name -RecoveryAttempted }.GetNewClosure()
                $attached = Attach-ZellijSession -Name $selectedEntry.Name -AllowEmergencyReset -RetryScript $retryScript
                if (-not $attached) {
                    Write-Host '[launcher] runtime 状態不明のまま attach に失敗しました。[r] repair を試してください。' -ForegroundColor Red
                }
                return $attached
            }
        }
    }
}

# managed セッション 1 件の削除を処理する。
# runtime present なら runtime/state 両方、managed-missing なら state only removal を行う。
function Remove-OneManagedSession {
    param(
        [Parameter(Mandatory)]
        [string]$Name,
        [Parameter(Mandatory)]
        [ValidateSet('present','missing')]
        [string]$Status,
        [switch]$SkipPrompt
    )

    if ($Status -eq 'missing') {
        if (-not $SkipPrompt) {
            $confirm = Read-Host ('セッション "{0}" は runtime に存在しません。launcher state からのみ削除しますか？ (はい / yes で確定)' -f $Name)
            if (-not (Test-ConfirmationInput -InputText $confirm)) {
                return $false
            }
        }
        $stateResult = Remove-ManagedSessionRecord -Name $Name
        if ($stateResult.Succeeded) {
            Write-Host ('[launcher] "{0}" を launcher state から削除しました。' -f $Name) -ForegroundColor Green
            return $true
        }
        return $false
    }

    if (-not $SkipPrompt) {
        $confirm = Read-Host ('managed セッション "{0}" を runtime と launcher state から削除しますか？ (はい / yes で確定)' -f $Name)
        if (-not (Test-ConfirmationInput -InputText $confirm)) {
            return $false
        }
    }

    Invoke-ZellijControlCommand -Arguments @('kill-session',$Name) -Description ('kill-session {0}' -f $Name) | Out-Null
    Invoke-ZellijControlCommand -Arguments @('delete-session',$Name,'--force') -Description ('delete-session {0}' -f $Name) | Out-Null

    $verifyResult = Get-RuntimeSessionNames
    if ($verifyResult.Status -notin @('success','empty')) {
        Write-Host ('[launcher] 警告: "{0}" の削除検証ができません。launcher state は変更していません。' -f $Name) -ForegroundColor Yellow
        return $false
    }
    if ($verifyResult.Sessions -contains $Name) {
        Write-Host ('[launcher] "{0}" はまだ runtime に残っています。launcher state は変更していません。' -f $Name) -ForegroundColor Yellow
        return $false
    }

    $stateResult = Remove-ManagedSessionRecord -Name $Name
    if ($stateResult.Succeeded) {
        Write-Host ('[launcher] "{0}" を runtime と launcher state から削除しました。' -f $Name) -ForegroundColor Green
        return $true
    }
    return $false
}

# managed セッションのみを削除対象にする delete UI。
# foreign を巻き込まず、managed-missing は state only removal として明示的に扱う。
function Remove-ZellijSessions {
    while ($true) {
        $inventory = Get-SessionInventory
        if ($inventory.StateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] state file が壊れています: {0}' -f $inventory.StateInfo.Message) -ForegroundColor Red
            return
        }
        if ($inventory.Runtime.Status -notin @('success','empty')) {
            Write-Host ('[launcher] runtime 状態が {0} のため、削除メニューは利用できません。' -f (Get-RuntimeStatusLabel -Status $inventory.Runtime.Status)) -ForegroundColor Yellow
            return
        }

        $entries = [System.Collections.Generic.List[PSCustomObject]]::new()
        Write-Host ''
        Write-Host '管理対象セッション:' -ForegroundColor Cyan

        foreach ($record in $inventory.ManagedPresent) {
            $entries.Add([PSCustomObject]@{ Name = $record.name; Status = 'present' })
            Write-Host ('  {0}. [存在] {1}' -f $entries.Count, $record.name)
        }
        foreach ($record in $inventory.ManagedMissing) {
            $entries.Add([PSCustomObject]@{ Name = $record.name; Status = 'missing' })
            Write-Host ('  {0}. [不在] {1}' -f $entries.Count, $record.name)
        }

        if ($entries.Count -eq 0) {
            Write-Host '削除対象の managed セッションはありません。' -ForegroundColor Yellow
            return
        }

        $deleteAllIndex = $entries.Count + 1
        Write-Host ('  {0}. [管理対象をすべて削除]' -f $deleteAllIndex) -ForegroundColor Red

        $selection = Read-Host '削除対象を選択 (番号 / 名前 / 空欄でキャンセル)'
        if ([string]::IsNullOrWhiteSpace($selection)) {
            return
        }

        $selectedEntry = $null
        $index = 0
        if ([int]::TryParse($selection, [ref]$index)) {
            if ($index -eq $deleteAllIndex) {
                $confirm = Read-Host 'managed セッションをすべて削除しますか？ (はい / yes で確定)'
                if (-not (Test-ConfirmationInput -InputText $confirm)) {
                    return
                }
                foreach ($entry in $entries) {
                    Remove-OneManagedSession -Name $entry.Name -Status $entry.Status -SkipPrompt | Out-Null
                }
                return
            }
            if ($index -ge 1 -and $index -le $entries.Count) {
                $selectedEntry = $entries[$index - 1]
            }
        }
        else {
            $selectedEntry = @($entries | Where-Object { $_.Name -eq $selection } | Select-Object -First 1)
        }

        if (-not $selectedEntry) {
            Write-Host '無効な選択です。' -ForegroundColor Yellow
            continue
        }

        Remove-OneManagedSession -Name $selectedEntry.Name -Status $selectedEntry.Status | Out-Null
        return
    }
}

function New-SessionName {
    while ($true) {
        $name = Read-Host '新しいセッション名 (英数字 / . / _ / -)'
        if ([string]::IsNullOrWhiteSpace($name)) {
            Write-Host 'セッション名は必須です。' -ForegroundColor Yellow
            continue
        }

        if ($name -notmatch '^[A-Za-z0-9._-]+$') {
            Write-Host '使用できるのは英数字、ドット、アンダースコア、ハイフンのみです。' -ForegroundColor Yellow
            continue
        }

        $runtimeResult = Get-RuntimeSessionNames
        if ($runtimeResult.Status -in @('success','empty') -and $runtimeResult.Sessions -contains $name) {
            Write-Host ('セッション "{0}" は既に存在します。[e] 既存セッションを使ってください。' -f $name) -ForegroundColor Yellow
            continue
        }

        $stateInfo = Read-LauncherState
        if ($stateInfo.Status -eq 'ok' -and (Get-ManagedSessionRecord -State $stateInfo.State -Name $name)) {
            Write-Host ('セッション "{0}" は既に launcher の管理対象です。' -f $name) -ForegroundColor Yellow
            continue
        }
        if ($stateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] state file が壊れています: {0}' -f $stateInfo.Message) -ForegroundColor Red
        }
        if ($runtimeResult.Status -in @('timeout','error')) {
            Write-Host ('[launcher] 警告: runtime セッション一覧を確認できないため、"{0}" の重複を検証できません。' -f $name) -ForegroundColor Yellow
        }

        return $name
    }
}

function Repair-ZellijZombies {
    # ゾンビ zellij サーバーの診断・クリーンアップ（手動実行用）。
    # 2経路で検出し、診断結果を表示し、ユーザー確認後にのみ kill を実行する。
    # 経路A: contract_version_1 メタデータ vs list-sessions 突合
    # 経路B: 全 zellij プロセス走査で ORPHAN（メタデータなし残留サーバー）検出
    param()

    try {
        Write-Host ''
        Write-Host '--- zellij repair: 診断中 ---' -ForegroundColor Cyan

        $contractDir = Join-Path $env:ZELLIJ_SOCKET_DIR 'contract_version_1'
        $inventory = Get-SessionInventory
        if ($inventory.StateInfo.Status -eq 'malformed') {
            Write-Host ('[repair] state file が壊れています: {0}' -f $inventory.StateInfo.Message) -ForegroundColor Red
        }

        if ($inventory.Runtime.Status -in @('success','empty')) {
            foreach ($record in $inventory.ManagedMissing) {
                Write-Host ('  管理対象だが runtime にない  {0}' -f $record.name) -ForegroundColor Yellow
            }
            foreach ($name in $inventory.ForeignSessions) {
                Write-Host ('  外部セッション             {0}' -f $name) -ForegroundColor DarkYellow
            }
        }
        elseif ($inventory.ManagedUnknown.Count -gt 0) {
            Write-Host ('[repair] runtime セッション一覧を確認できません ({0})。managed セッションの状態も不明です。' -f (Get-RuntimeStatusLabel -Status $inventory.Runtime.Status)) -ForegroundColor Yellow
        }

        # --- list-sessions の扱いを success/empty/timeout/error で分ける ---
        $listUnknown = $inventory.Runtime.Status -in @('timeout','error')
        $healthySessions = if ($inventory.Runtime.Status -eq 'success') { @($inventory.Runtime.Sessions) } else { @() }
        if ($listUnknown) {
            Write-Host ('[repair] 警告: runtime セッション一覧を確認できません ({0})。' -f (Get-RuntimeStatusLabel -Status $inventory.Runtime.Status)) -ForegroundColor Yellow
        }

        # kill 候補と表示専用を分けて収集
        $killTargets = [System.Collections.Generic.List[PSCustomObject]]::new()
        $staleCount = 0
        # 経路A で処理済みの PID を記録（経路B で除外用）
        $knownPids = [System.Collections.Generic.HashSet[int]]::new()

        # --- 経路A: メタデータベース ---
        $metaFiles = @()
        if (Test-Path $contractDir) {
            $metaFiles = @(Get-ChildItem -Path $contractDir -File -ErrorAction SilentlyContinue)
        }

        foreach ($file in $metaFiles) {
            $sessionName = $file.Name
            $pidText = Get-Content $file.FullName -ErrorAction SilentlyContinue
            $serverPid = 0

            # PID 読み取り失敗 → stale
            if (-not $pidText -or -not [int]::TryParse($pidText.Trim(), [ref]$serverPid)) {
                Remove-Item $file.FullName -Force -ErrorAction SilentlyContinue
                $staleCount++
                continue
            }

            $knownPids.Add($serverPid) | Out-Null

            $proc = Get-Process -Id $serverPid -ErrorAction SilentlyContinue

            # プロセスが存在しない or zellij でない → stale（PID 再利用の安全弁）
            if (-not $proc -or $proc.ProcessName -ne 'zellij') {
                Remove-Item $file.FullName -Force -ErrorAction SilentlyContinue
                $staleCount++
                continue
            }

            # list-sessions の結果と突合
            if ($listUnknown) {
                # timeout/error 時は正常/異常の判定不能 → UNKNOWN
                $killTargets.Add([PSCustomObject]@{
                    Label   = 'UNKNOWN'
                    Session = $sessionName
                    PID     = $serverPid
                    Started = $proc.StartTime
                    Source  = 'metadata'
                })
            }
            elseif ($healthySessions -contains $sessionName) {
                # 健全なセッション → OK
                Write-Host ('  正常      {0} (PID {1})' -f $sessionName, $serverPid) -ForegroundColor Green
            }
            else {
                # list-sessions に出ないが zellij プロセスは稼働中 → ZOMBIE 候補
                $killTargets.Add([PSCustomObject]@{
                    Label   = 'ZOMBIE'
                    Session = $sessionName
                    PID     = $serverPid
                    Started = $proc.StartTime
                    Source  = 'metadata'
                })
            }
        }

        # --- 経路B: プロセスベース（メタデータなし残留サーバー検出）---
        $allZellijProcs = @(Get-Process -Name zellij -ErrorAction SilentlyContinue)
        # 経路A で処理済みの PID を除外
        $unknownProcs = @($allZellijProcs | Where-Object { -not $knownPids.Contains($_.Id) })

        if ($unknownProcs.Count -gt 0) {
            # コマンドライン取得を試みる（Get-CimInstance は権限不足で失敗する場合がある）
            $cmdLines = @{}
            $cimFailed = $false
            try {
                $pids = $unknownProcs | ForEach-Object { $_.Id }
                $filter = ($pids | ForEach-Object { "ProcessId=$_" }) -join ' OR '
                $cimResults = Get-CimInstance Win32_Process -Filter $filter -ErrorAction Stop
                foreach ($c in $cimResults) {
                    $cmdLines[$c.ProcessId] = $c.CommandLine
                }
            }
            catch {
                $cimFailed = $true
            }

            foreach ($p in $unknownProcs) {
                $cmdLine = $cmdLines[$p.Id]

                if ($cimFailed) {
                    # CIM 不可: サーバー/クライアント判別不能 → UNINSPECTED（表示のみ、kill 対象外）
                    Write-Host ('  判定不能  PID {0}  開始 {1}  (cmdline unavailable)' -f $p.Id, $p.StartTime) -ForegroundColor DarkYellow
                }
                elseif ($cmdLine -and $cmdLine -match '--server') {
                    # サーバープロセスだがメタデータなし → ORPHAN
                    $killTargets.Add([PSCustomObject]@{
                        Label   = 'ORPHAN'
                        Session = '(no metadata)'
                        PID     = $p.Id
                        Started = $p.StartTime
                        Source  = "cmdline: $cmdLine"
                    })
                }
                # else: クライアントプロセス（attach 等）→ 表示も kill もしない
            }
        }

        # --- 結果サマリ ---
        if ($staleCount -gt 0) {
            Write-Host ('[repair] stale metadata を {0} 件削除しました。' -f $staleCount) -ForegroundColor DarkGray
        }

        if ($killTargets.Count -eq 0) {
            if ($allZellijProcs.Count -gt 0) {
                Write-Host '[repair] 分類可能な zombie / orphan server は見つかりませんでしたが、zellij runtime は残っています。' -ForegroundColor Yellow
                Invoke-ZellijEmergencyReset -Reason 'repair では分類できない zellij runtime が残っています。' | Out-Null
                return
            }

            Write-Host '[repair] zombie / orphan server は検出されませんでした。' -ForegroundColor Green
            return
        }

        # kill 候補の一覧表示
        Write-Host ''
        Write-Host '停止候補:' -ForegroundColor Red
        foreach ($t in $killTargets) {
            $color = switch ($t.Label) {
                'ZOMBIE'  { 'Red' }
                'ORPHAN'  { 'Red' }
                'UNKNOWN' { 'Yellow' }
            }
            Write-Host ('  {0,-10} session={1}  PID={2}  開始={3}' -f $t.Label, $t.Session, $t.PID, $t.Started) -ForegroundColor $color
        }

        $confirm = Read-Host 'これらを停止しますか？ (はい / yes で確定)'
        if (-not (Test-ConfirmationInput -InputText $confirm)) {
            Write-Host '[repair] キャンセルしました。' -ForegroundColor Yellow
            return
        }

        foreach ($t in $killTargets) {
            try {
                Stop-Process -Id $t.PID -Force -ErrorAction Stop
                Write-Host ('  PID {0} を停止しました ({1})' -f $t.PID, $t.Label) -ForegroundColor Green
            }
            catch {
                Write-Host ('  PID {0} の停止に失敗しました: {1}' -f $t.PID, $_) -ForegroundColor Red
            }
            # メタデータファイルがあれば削除
            if ($t.Source -eq 'metadata') {
                $metaPath = Join-Path $contractDir $t.Session
                Remove-Item $metaPath -Force -ErrorAction SilentlyContinue
            }
        }
        Write-Host '[repair] 完了しました。' -ForegroundColor Green
    }
    catch {
        Write-Host ('[repair] エラー: {0}' -f $_) -ForegroundColor Red
    }
}

# --- メイン ---

if (-not $env:ZELLIJ_DEFAULT_SESSION) {
    $env:ZELLIJ_DEFAULT_SESSION = 'main'
}

$defaultSession = $env:ZELLIJ_DEFAULT_SESSION

$script:launcherDone = $false

Start-LauncherStateBootstrap

# ブローカー生存確認: SSH 共有セッションの前提条件。
# 停止中なら自動起動を試み、失敗しても launcher の起動は止めない（PC 単体では不要なため）。
if (-not (Test-BrokerAlive)) {
    Write-Host '[launcher] Broker が停止しています。起動を試みます...' -ForegroundColor Yellow
    if (Ensure-BrokerRunning -WaitTimeoutMs 5000) {
        Write-Host '[launcher] Broker を起動しました。' -ForegroundColor Green
    }
    else {
        Write-Host '[launcher] Broker を起動できませんでした。SSH からのセッション作成が制限されます。' -ForegroundColor Yellow
    }
}

while (-not $script:launcherDone) {
    Write-Host ''
    Write-Host ('zellij launcher (既定セッション: {0}) [build: {1}]' -f $defaultSession, $script:LauncherBuildId) -ForegroundColor Cyan
    Write-Host '  [Enter] 既定セッションを開く'
    Write-Host '  [e]     既存セッションを選ぶ'
    Write-Host '  [n]     新しいセッションを作成'
    Write-Host '  [d]     セッションを削除'
    Write-Host '  [r]     repair (zombie / orphan server を診断・停止)'
    Write-Host '  [b]     通常の PowerShell に入る'

    $choice = Read-Host '選択'
    if ([string]::IsNullOrWhiteSpace($choice)) {
        $ok = Open-DefaultSession -Name $defaultSession
        if ($ok -ne $false) { $script:launcherDone = $true }
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'e') {
        $ok = Select-ExistingSession
        if ($ok -ne $false) { $script:launcherDone = $true }
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'n') {
        $name = New-SessionName
        $ok = Start-ManagedCreateAndAttach -Name $name
        if ($ok -ne $false) { $script:launcherDone = $true }
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'd') {
        Remove-ZellijSessions
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'r') {
        Repair-ZellijZombies
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'b') {
        $script:launcherDone = $true
    }
    else {
        Write-Host '不明な選択です。' -ForegroundColor Yellow
    }
}
