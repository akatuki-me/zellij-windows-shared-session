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
    Write-Host ('zellij was not found at {0}. Staying in plain PowerShell.' -f $script:ZellijPath) -ForegroundColor Yellow
    return
}

# 非対話検出（SCP/SFTP/コマンド実行 保護）
if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
    return
}

if ($Host.Name -ne 'ConsoleHost') {
    # VS Code 統合ターミナル等では別ホスト名になり、ここでスキップされる。
    # 意図しないスキップの切り分け用に 1 行出力する（PoC 期間中）。
    Write-Host ('[zellij launcher] skipped: Host={0}' -f $Host.Name) -ForegroundColor DarkYellow
    return
}

# --- セッション操作関数 ---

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
            $proc.WaitForExit(2000)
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
function Get-RuntimeSessionNames {
    param(
        [int]$TimeoutMs = 5000
    )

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

# state を temp -> replace で保存する。
# Windows 上で中途半端な JSON を残さないため、atomic write を強制する。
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

    if (Test-Path $script:LauncherStatePath) {
        [IO.File]::Replace($tmpPath, $script:LauncherStatePath, $null, $true)
    }
    else {
        Move-Item -Path $tmpPath -Destination $script:LauncherStatePath
    }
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
        Write-Host ('[launcher] Warning: state lock is busy. Skipping {0}.' -f $Operation) -ForegroundColor Yellow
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
            Write-Host ('[launcher] State file is malformed: {0}' -f $stateInfo.Message) -ForegroundColor Red
            return [PSCustomObject]@{
                Succeeded = $false
                Reason    = 'malformed'
                State     = $null
            }
        }

        $state = $stateInfo.State
        $remaining = @($state.sessions | Where-Object { $_.name -ne $Name })
        $remaining += [PSCustomObject]@{
            name        = $Name
            origin      = $Origin
            created_via = $CreatedVia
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
            Write-Host ('[launcher] State file is malformed: {0}' -f $stateInfo.Message) -ForegroundColor Red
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
            Write-Host ('[launcher] State file is malformed: {0}' -f $stateInfo.Message) -ForegroundColor Red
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
    Write-Host 'Launcher state is not initialized yet.' -ForegroundColor Cyan
    Write-Host 'Select existing runtime sessions to migrate into managed state.' -ForegroundColor Cyan
    for ($i = 0; $i -lt $runtimeResult.Sessions.Count; $i++) {
        Write-Host ('  {0}. {1}' -f ($i + 1), $runtimeResult.Sessions[$i])
    }

    $selection = Read-Host 'Bootstrap which sessions? (numbers, names, all, blank to skip)'
    if ([string]::IsNullOrWhiteSpace($selection)) {
        return
    }

    $selectedNames = @(Resolve-MultiSessionSelection -Names $runtimeResult.Sessions -Selection $selection)
    if ($selectedNames.Count -eq 0) {
        Write-Host '[launcher] Bootstrap skipped: no valid sessions were selected.' -ForegroundColor Yellow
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
            Write-Host ('[launcher] State file is malformed: {0}' -f $latestStateInfo.Message) -ForegroundColor Red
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
        Write-Host '[launcher] Bootstrap skipped because another launcher is initializing state.' -ForegroundColor Yellow
        return
    }
    if ($bootstrapResult.Succeeded) {
        Write-Host ('[launcher] Bootstrapped {0} session(s) into managed state.' -f $selectedNames.Count) -ForegroundColor Green
    }
}

function Get-ZellijSessionNames {
    $runtimeResult = Get-RuntimeSessionNames
    if ($runtimeResult.Status -eq 'timeout') {
        # タイムアウト: 呼び出し元には空配列を返すが、ユーザーに警告を出す
        Write-Host '[launcher] Warning: list-sessions did not respond within 5s. Session list may be incomplete.' -ForegroundColor Yellow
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

function Request-BrokerCreateSession {
    # SSH 経由で新規セッションを作る場合、ブローカー経由でデスクトップ権限で作成する。
    # デスクトップ権限で作成された named pipe はどちらのログオンセッションからも attach 可能。
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $brokerDir = Join-Path $HOME '.local\share\zellij\broker'
    $requestFile = Join-Path $brokerDir 'create-request.txt'
    $responseFile = Join-Path $brokerDir 'create-response.txt'

    # ブローカー生存チェック
    $brokerAlive = Test-BrokerAlive

    # 不在ならタスクスケジューラ経由で起動を試みる
    if (-not $brokerAlive) {
        Write-Host 'Broker not running. Attempting to start...' -ForegroundColor Yellow
        Start-ScheduledTask -TaskName 'ZellijSessionBroker' -ErrorAction SilentlyContinue
        $deadline = [datetime]::UtcNow.AddSeconds(10)
        while ([datetime]::UtcNow -lt $deadline) {
            Start-Sleep -Milliseconds 500
            if (Test-BrokerAlive) {
                $brokerAlive = $true
                break
            }
        }
        if (-not $brokerAlive) {
            Write-Host 'Broker could not be started. Create session from PC instead.' -ForegroundColor Red
            return $false
        }
        Write-Host 'Broker started.' -ForegroundColor Green
    }

    # 古いレスポンスを削除
    if (Test-Path $responseFile) { Remove-Item $responseFile -Force }

    # リクエスト送信
    Set-Content -Path $requestFile -Value $Name

    # レスポンス待機（最大 10 秒）
    $waited = 0
    while (-not (Test-Path $responseFile) -and $waited -lt 10000) {
        Start-Sleep -Milliseconds 200
        $waited += 200
    }

    if (-not (Test-Path $responseFile)) {
        Write-Host 'Broker did not respond within 10 seconds.' -ForegroundColor Red
        return $false
    }

    $response = (Get-Content $responseFile -First 1).Trim()
    Remove-Item $responseFile -Force

    # セッション名の完全一致で検証（古い別セッションのレスポンス混入を防ぐ）
    if ($response -eq "OK:$Name") {
        return $true
    }
    else {
        Write-Host ('Broker error: {0}' -f $response) -ForegroundColor Red
        return $false
    }
}

# 対話 attach を担当する。
# attach 自体は foreground 動作なのでタイムアウトで包まず、成功可否だけを呼び出し元へ返す。
function Attach-ZellijSession {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    & $script:ZellijPath attach $Name
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
        return $false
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
        Write-Host ('[launcher] Create timed out for "{0}".' -f $Name) -ForegroundColor Red
        return [PSCustomObject]@{
            Succeeded = $false
            Reason    = 'create-timeout'
        }
    }
    if ($invokeResult.ExitCode -ne 0) {
        $details = (($invokeResult.Output, $invokeResult.ErrorOutput) -join ' ').Trim()
        if ($details) {
            Write-Host ('[launcher] Create failed for "{0}": {1}' -f $Name, $details) -ForegroundColor Red
        }
        else {
            Write-Host ('[launcher] Create failed for "{0}" with exit code {1}.' -f $Name, $invokeResult.ExitCode) -ForegroundColor Red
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
        [string]$Name
    )

    $createResult = Start-ZellijRuntimeCreate -Name $Name
    if (-not $createResult.Succeeded) {
        return $false
    }

    $createdVia = if ($env:SSH_CONNECTION) { 'ssh-broker' } else { 'local' }
    $verifyResult = Get-RuntimeSessionNames

    if ($verifyResult.Status -eq 'success' -and $verifyResult.Sessions -contains $Name) {
        $stateResult = Add-ManagedSessionRecord -Name $Name -Origin 'created' -CreatedVia $createdVia
        if (-not $stateResult.Succeeded) {
            Write-Host ('[launcher] Warning: session "{0}" was created, but state recording failed. It will appear as foreign next time.' -f $Name) -ForegroundColor Yellow
        }
        return (Attach-ZellijSession -Name $Name)
    }

    if ($verifyResult.Status -in @('timeout','error')) {
        Write-Host ('[launcher] Warning: runtime verification for "{0}" is unavailable. Attaching without state registration.' -f $Name) -ForegroundColor Yellow
        return (Attach-ZellijSession -Name $Name)
    }

    Write-Host ('[launcher] Create anomaly: "{0}" was requested, but runtime did not report that session.' -f $Name) -ForegroundColor Red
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
        Write-Host ('[launcher] State file is malformed: {0}' -f $stateInfo.Message) -ForegroundColor Red
    }

    if ($runtimeResult.Status -in @('success','empty')) {
        if ($runtimeResult.Sessions -contains $Name) {
            return (Attach-ZellijSession -Name $Name)
        }
        return (Start-ManagedCreateAndAttach -Name $Name)
    }

    if ($managedRecord) {
        Write-Host ('[launcher] Warning: runtime status is unknown. Trying to attach managed default session "{0}" directly.' -f $Name) -ForegroundColor Yellow
        return (Attach-ZellijSession -Name $Name)
    }

    Write-Host ('[launcher] Warning: runtime status is unknown. Trying to attach default session "{0}" directly.' -f $Name) -ForegroundColor Yellow
    if (Attach-ZellijSession -Name $Name) {
        return $true
    }
    Write-Host '[launcher] Default session could not be attached while runtime status is unknown.' -ForegroundColor Red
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
        Write-Host ('[launcher] {0} timed out.' -f $Description) -ForegroundColor Yellow
        return [PSCustomObject]@{
            Succeeded = $false
            Reason    = 'timeout'
        }
    }
    if ($invokeResult.ExitCode -ne 0) {
        $details = (($invokeResult.Output, $invokeResult.ErrorOutput) -join ' ').Trim()
        if ($details) {
            Write-Host ('[launcher] {0} returned an error: {1}' -f $Description, $details) -ForegroundColor Yellow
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
        [string]$Name
    )

    $createResult = Start-ZellijRuntimeCreate -Name $Name
    if (-not $createResult.Succeeded) {
        return $false
    }

    $verifyResult = Get-RuntimeSessionNames
    if ($verifyResult.Status -eq 'success' -and $verifyResult.Sessions -contains $Name) {
        return (Attach-ZellijSession -Name $Name)
    }
    if ($verifyResult.Status -in @('timeout','error')) {
        Write-Host ('[launcher] Warning: runtime verification for recreated session "{0}" is unavailable. Trying direct attach.' -f $Name) -ForegroundColor Yellow
        return (Attach-ZellijSession -Name $Name)
    }

    Write-Host ('[launcher] Recreate anomaly: runtime did not report "{0}" after recreate.' -f $Name) -ForegroundColor Red
    return $false
}

# foreign セッションを launcher state へ取り込み、そのまま attach する。
# state 記録に失敗しても利用開始は止めず、次回も foreign として扱えるようにする。
function Import-ForeignSessionAndAttach {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $confirm = Read-Host ('Import "{0}" into launcher state and attach? (yes to confirm)' -f $Name)
    if ($confirm -ne 'yes') {
        return $false
    }

    $stateResult = Add-ManagedSessionRecord -Name $Name -Origin 'imported' -CreatedVia 'import'
    if (-not $stateResult.Succeeded) {
        Write-Host ('[launcher] Warning: "{0}" will be attached without state registration.' -f $Name) -ForegroundColor Yellow
    }

    return (Attach-ZellijSession -Name $Name)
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
        Write-Host ('Managed session "{0}" is missing from runtime.' -f $Name) -ForegroundColor Yellow
        Write-Host '  [r] recreate runtime session'
        Write-Host '  [u] unmanage from launcher state'
        Write-Host '  [Enter] cancel'
        $choice = Read-Host 'Selection'

        if ([string]::IsNullOrWhiteSpace($choice)) {
            return $false
        }

        switch ($choice.Trim().ToLowerInvariant()) {
            'r' { return (Restore-ManagedSessionAndAttach -Name $Name) }
            'u' {
                $confirm = Read-Host ('Remove "{0}" from launcher state only? (yes to confirm)' -f $Name)
                if ($confirm -ne 'yes') {
                    return $false
                }
                $stateResult = Remove-ManagedSessionRecord -Name $Name
                if ($stateResult.Succeeded) {
                    Write-Host ('[launcher] "{0}" was removed from launcher state.' -f $Name) -ForegroundColor Green
                }
                return $false
            }
            default { Write-Host 'Unknown selection.' -ForegroundColor Yellow }
        }
    }
}

# existing メニュー全体を処理する。
# runtime 正常時は managed/foreign/anomaly を出し分け、runtime degraded 時は managed/status unknown のみを扱う。
function Select-ExistingSession {
    while ($true) {
        $inventory = Get-SessionInventory
        if ($inventory.StateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] State file is malformed: {0}' -f $inventory.StateInfo.Message) -ForegroundColor Red
        }

        Write-Host ''
        Write-Host 'Existing sessions:' -ForegroundColor Cyan

        $entries = [System.Collections.Generic.List[PSCustomObject]]::new()
        if ($inventory.Runtime.Status -in @('success','empty')) {
            if ($inventory.ManagedPresent.Count -gt 0) {
                Write-Host 'Managed:' -ForegroundColor Green
                foreach ($record in $inventory.ManagedPresent) {
                    $entries.Add([PSCustomObject]@{ Name = $record.name; Kind = 'managed-present' })
                    Write-Host ('  {0}. [managed] {1}' -f $entries.Count, $record.name)
                }
            }

            if ($inventory.ForeignSessions.Count -gt 0) {
                Write-Host 'Foreign:' -ForegroundColor DarkYellow
                foreach ($name in $inventory.ForeignSessions) {
                    $entries.Add([PSCustomObject]@{ Name = $name; Kind = 'foreign' })
                    Write-Host ('  {0}. [foreign] {1}' -f $entries.Count, $name)
                }
            }

            if ($inventory.ManagedMissing.Count -gt 0) {
                Write-Host 'Anomalies:' -ForegroundColor Yellow
                foreach ($record in $inventory.ManagedMissing) {
                    $entries.Add([PSCustomObject]@{ Name = $record.name; Kind = 'managed-missing' })
                    Write-Host ('  {0}. [anomaly] {1} (managed missing)' -f $entries.Count, $record.name)
                }
            }
        }
        else {
            Write-Host ('[launcher] Warning: runtime sessions could not be verified ({0}).' -f $inventory.Runtime.Status) -ForegroundColor Yellow
            if ($inventory.ManagedUnknown.Count -gt 0) {
                foreach ($record in $inventory.ManagedUnknown) {
                    $entries.Add([PSCustomObject]@{ Name = $record.name; Kind = 'managed-unknown' })
                    Write-Host ('  {0}. [managed / status unknown] {1}' -f $entries.Count, $record.name)
                }
            }
            Write-Host '  Foreign runtime sessions are unavailable until runtime recovers.' -ForegroundColor DarkYellow
        }

        if ($entries.Count -eq 0) {
            Write-Host 'No selectable sessions were found.' -ForegroundColor Yellow
            return $false
        }

        $selection = Read-Host 'Select session number or name (blank to cancel)'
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
            Write-Host 'Invalid session selection.' -ForegroundColor Yellow
            continue
        }

        switch ($selectedEntry.Kind) {
            'managed-present' { return (Attach-ZellijSession -Name $selectedEntry.Name) }
            'foreign' { return (Import-ForeignSessionAndAttach -Name $selectedEntry.Name) }
            'managed-missing' { return (Resolve-ManagedMissingSession -Name $selectedEntry.Name) }
            'managed-unknown' {
                Write-Host ('[launcher] Warning: runtime status is unknown. Trying to attach "{0}" directly.' -f $selectedEntry.Name) -ForegroundColor Yellow
                $attached = Attach-ZellijSession -Name $selectedEntry.Name
                if (-not $attached) {
                    Write-Host '[launcher] Attach failed while runtime status was unknown. Try [r] repair.' -ForegroundColor Red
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
            $confirm = Read-Host ('Session "{0}" is missing from runtime. Remove it from launcher state only? (yes to confirm)' -f $Name)
            if ($confirm -ne 'yes') {
                return $false
            }
        }
        $stateResult = Remove-ManagedSessionRecord -Name $Name
        if ($stateResult.Succeeded) {
            Write-Host ('[launcher] Removed "{0}" from launcher state.' -f $Name) -ForegroundColor Green
            return $true
        }
        return $false
    }

    if (-not $SkipPrompt) {
        $confirm = Read-Host ('Delete managed session "{0}" from runtime and launcher state? (yes to confirm)' -f $Name)
        if ($confirm -ne 'yes') {
            return $false
        }
    }

    Invoke-ZellijControlCommand -Arguments @('kill-session',$Name) -Description ('kill-session {0}' -f $Name) | Out-Null
    Invoke-ZellijControlCommand -Arguments @('delete-session',$Name,'--force') -Description ('delete-session {0}' -f $Name) | Out-Null

    $verifyResult = Get-RuntimeSessionNames
    if ($verifyResult.Status -notin @('success','empty')) {
        Write-Host ('[launcher] Warning: delete verification for "{0}" is unavailable. Launcher state was not changed.' -f $Name) -ForegroundColor Yellow
        return $false
    }
    if ($verifyResult.Sessions -contains $Name) {
        Write-Host ('[launcher] "{0}" is still present in runtime. Launcher state was not changed.' -f $Name) -ForegroundColor Yellow
        return $false
    }

    $stateResult = Remove-ManagedSessionRecord -Name $Name
    if ($stateResult.Succeeded) {
        Write-Host ('[launcher] Deleted "{0}" from runtime and launcher state.' -f $Name) -ForegroundColor Green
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
            Write-Host ('[launcher] State file is malformed: {0}' -f $inventory.StateInfo.Message) -ForegroundColor Red
            return
        }
        if ($inventory.Runtime.Status -notin @('success','empty')) {
            Write-Host ('[launcher] Delete is unavailable because runtime status is {0}.' -f $inventory.Runtime.Status) -ForegroundColor Yellow
            return
        }

        $entries = [System.Collections.Generic.List[PSCustomObject]]::new()
        Write-Host ''
        Write-Host 'Managed sessions:' -ForegroundColor Cyan

        foreach ($record in $inventory.ManagedPresent) {
            $entries.Add([PSCustomObject]@{ Name = $record.name; Status = 'present' })
            Write-Host ('  {0}. [present] {1}' -f $entries.Count, $record.name)
        }
        foreach ($record in $inventory.ManagedMissing) {
            $entries.Add([PSCustomObject]@{ Name = $record.name; Status = 'missing' })
            Write-Host ('  {0}. [missing] {1}' -f $entries.Count, $record.name)
        }

        if ($entries.Count -eq 0) {
            Write-Host 'No managed sessions to delete.' -ForegroundColor Yellow
            return
        }

        $deleteAllIndex = $entries.Count + 1
        Write-Host ('  {0}. [Delete ALL managed]' -f $deleteAllIndex) -ForegroundColor Red

        $selection = Read-Host 'Delete which? (number, name, or blank to cancel)'
        if ([string]::IsNullOrWhiteSpace($selection)) {
            return
        }

        $selectedEntry = $null
        $index = 0
        if ([int]::TryParse($selection, [ref]$index)) {
            if ($index -eq $deleteAllIndex) {
                $confirm = Read-Host 'Delete ALL managed sessions? (yes to confirm)'
                if ($confirm -ne 'yes') {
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
            Write-Host 'Invalid selection.' -ForegroundColor Yellow
            continue
        }

        Remove-OneManagedSession -Name $selectedEntry.Name -Status $selectedEntry.Status | Out-Null
        return
    }
}

function New-SessionName {
    while ($true) {
        $name = Read-Host 'New session name (letters, numbers, dot, underscore, hyphen)'
        if ([string]::IsNullOrWhiteSpace($name)) {
            Write-Host 'Session name is required.' -ForegroundColor Yellow
            continue
        }

        if ($name -notmatch '^[A-Za-z0-9._-]+$') {
            Write-Host 'Only letters, numbers, dot, underscore, and hyphen are allowed.' -ForegroundColor Yellow
            continue
        }

        $runtimeResult = Get-RuntimeSessionNames
        if ($runtimeResult.Status -in @('success','empty') -and $runtimeResult.Sessions -contains $name) {
            Write-Host ('Session "{0}" already exists. Choose Existing instead.' -f $name) -ForegroundColor Yellow
            continue
        }

        $stateInfo = Read-LauncherState
        if ($stateInfo.Status -eq 'ok' -and (Get-ManagedSessionRecord -State $stateInfo.State -Name $name)) {
            Write-Host ('Session "{0}" is already managed by the launcher.' -f $name) -ForegroundColor Yellow
            continue
        }
        if ($stateInfo.Status -eq 'malformed') {
            Write-Host ('[launcher] State file is malformed: {0}' -f $stateInfo.Message) -ForegroundColor Red
        }
        if ($runtimeResult.Status -in @('timeout','error')) {
            Write-Host ('[launcher] Warning: runtime session list is unavailable. Duplicate runtime names cannot be verified for "{0}".' -f $name) -ForegroundColor Yellow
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
        Write-Host '--- zellij repair: diagnosing... ---' -ForegroundColor Cyan

        $contractDir = Join-Path $env:ZELLIJ_SOCKET_DIR 'contract_version_1'
        $inventory = Get-SessionInventory
        if ($inventory.StateInfo.Status -eq 'malformed') {
            Write-Host ('[repair] State file is malformed: {0}' -f $inventory.StateInfo.Message) -ForegroundColor Red
        }

        if ($inventory.Runtime.Status -in @('success','empty')) {
            foreach ($record in $inventory.ManagedMissing) {
                Write-Host ('  MANAGED-MISSING  {0}' -f $record.name) -ForegroundColor Yellow
            }
            foreach ($name in $inventory.ForeignSessions) {
                Write-Host ('  FOREIGN         {0}' -f $name) -ForegroundColor DarkYellow
            }
        }
        elseif ($inventory.ManagedUnknown.Count -gt 0) {
            Write-Host ('[repair] Runtime session list is unavailable ({0}); managed runtime status is unknown.' -f $inventory.Runtime.Status) -ForegroundColor Yellow
        }

        # --- list-sessions の扱いを success/empty/timeout/error で分ける ---
        $listUnknown = $inventory.Runtime.Status -in @('timeout','error')
        $healthySessions = if ($inventory.Runtime.Status -eq 'success') { @($inventory.Runtime.Sessions) } else { @() }
        if ($listUnknown) {
            Write-Host ('[repair] Warning: runtime session list is unavailable ({0}).' -f $inventory.Runtime.Status) -ForegroundColor Yellow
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
                Write-Host ('  OK       {0} (PID {1})' -f $sessionName, $serverPid) -ForegroundColor Green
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
                    Write-Host ('  UNINSPECTED  PID {0}  started {1}  (cmdline unavailable)' -f $p.Id, $p.StartTime) -ForegroundColor DarkYellow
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
            Write-Host ('[repair] {0} stale metadata file(s) removed.' -f $staleCount) -ForegroundColor DarkGray
        }

        if ($killTargets.Count -eq 0) {
            Write-Host '[repair] No zombie/orphan servers detected.' -ForegroundColor Green
            return
        }

        # kill 候補の一覧表示
        Write-Host ''
        Write-Host 'Kill candidates:' -ForegroundColor Red
        foreach ($t in $killTargets) {
            $color = switch ($t.Label) {
                'ZOMBIE'  { 'Red' }
                'ORPHAN'  { 'Red' }
                'UNKNOWN' { 'Yellow' }
            }
            Write-Host ('  {0,-10} session={1}  PID={2}  started={3}' -f $t.Label, $t.Session, $t.PID, $t.Started) -ForegroundColor $color
        }

        $confirm = Read-Host 'Kill these? (yes to confirm)'
        if ($confirm -ne 'yes') {
            Write-Host '[repair] Cancelled.' -ForegroundColor Yellow
            return
        }

        foreach ($t in $killTargets) {
            try {
                Stop-Process -Id $t.PID -Force -ErrorAction Stop
                Write-Host ('  Killed PID {0} ({1})' -f $t.PID, $t.Label) -ForegroundColor Green
            }
            catch {
                Write-Host ('  Failed to kill PID {0}: {1}' -f $t.PID, $_) -ForegroundColor Red
            }
            # メタデータファイルがあれば削除
            if ($t.Source -eq 'metadata') {
                $metaPath = Join-Path $contractDir $t.Session
                Remove-Item $metaPath -Force -ErrorAction SilentlyContinue
            }
        }
        Write-Host '[repair] Done.' -ForegroundColor Green
    }
    catch {
        Write-Host ('[repair] Error: {0}' -f $_) -ForegroundColor Red
    }
}

# --- メイン ---

if (-not $env:ZELLIJ_DEFAULT_SESSION) {
    $env:ZELLIJ_DEFAULT_SESSION = 'main'
}

$defaultSession = $env:ZELLIJ_DEFAULT_SESSION

$script:launcherDone = $false

Start-LauncherStateBootstrap

while (-not $script:launcherDone) {
    Write-Host ''
    Write-Host ('zellij launcher (default session: {0})' -f $defaultSession) -ForegroundColor Cyan
    Write-Host '  [Enter] open default session'
    Write-Host '  [e]     choose existing session'
    Write-Host '  [n]     create new session'
    Write-Host '  [d]     delete sessions'
    Write-Host '  [r]     repair (diagnose/kill zombie servers)'
    Write-Host '  [b]     bypass to plain PowerShell'

    $choice = Read-Host 'Selection'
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
        Write-Host 'Unknown selection.' -ForegroundColor Yellow
    }
}
