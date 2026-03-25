[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# IPC パス固定（#4870 対策: ローカル/SSH 間で GetTempPath() が異なる可能性を回避）
# 全 zellij コマンドがこの変数を参照するため、ガード条件より前にセットする。
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'

$script:ZellijPath = Join-Path $HOME '.local\bin\zellij.exe'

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

function Get-ZellijSessionNames {
    if (-not (Test-Path $script:ZellijPath)) {
        return @()
    }

    $raw = & $script:ZellijPath list-sessions --short --no-formatting 2>$null
    if ($LASTEXITCODE -ne 0) {
        return @()
    }

    # 出力が単一文字列（改行区切り）の場合を考慮し、明示的に行分割する
    $result = @($raw) | ForEach-Object { $_ -split "`n" } |
        ForEach-Object { $_.Trim() } | Where-Object { $_ }
    return @($result)
}

function Test-ZellijSessionExists {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    $sessions = Get-ZellijSessionNames
    return ($sessions -contains $Name)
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

function Enter-ZellijSession {
    # 成功時 $true、失敗時 $false を返す。呼び出し元はこの値で launcherDone を制御する。
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    # SSH 経由で既存セッションがない場合、ブローカー経由でデスクトップ権限で作成する
    $sessionExists = Test-ZellijSessionExists -Name $Name
    if (-not $sessionExists -and $env:SSH_CONNECTION) {
        $created = Request-BrokerCreateSession -Name $Name
        if (-not $created) {
            Write-Host 'Cannot create shared session from SSH without broker.' -ForegroundColor Red
            return $false
        }
    }

    # --create: 存在すれば attach、なければ作成して attach
    & $script:ZellijPath attach --create $Name
    if ($LASTEXITCODE -and $LASTEXITCODE -ne 0) {
        return $false
    }
    return $true
}

function Select-ExistingSession {
    while ($true) {
        $sessions = @(Get-ZellijSessionNames)
        if (-not $sessions) {
            Write-Host 'No existing zellij sessions were found.' -ForegroundColor Yellow
            return $null
        }

        Write-Host ''
        Write-Host 'Existing sessions:' -ForegroundColor Cyan
        for ($i = 0; $i -lt $sessions.Count; $i++) {
            Write-Host ('  {0}. {1}' -f ($i + 1), $sessions[$i])
        }

        $selection = Read-Host 'Select session number or name (blank to cancel)'
        if ([string]::IsNullOrWhiteSpace($selection)) {
            return $null
        }

        $index = 0
        if ([int]::TryParse($selection, [ref]$index)) {
            if ($index -ge 1 -and $index -le $sessions.Count) {
                return $sessions[$index - 1]
            }
        }
        elseif ($sessions -contains $selection) {
            return $selection
        }

        Write-Host 'Invalid session selection.' -ForegroundColor Yellow
    }
}

function Remove-ZellijSessions {
    while ($true) {
        $sessions = @(Get-ZellijSessionNames)
        if (-not $sessions) {
            Write-Host 'No sessions to delete.' -ForegroundColor Yellow
            return
        }

        Write-Host ''
        Write-Host 'Sessions:' -ForegroundColor Cyan
        for ($i = 0; $i -lt $sessions.Count; $i++) {
            Write-Host ('  {0}. {1}' -f ($i + 1), $sessions[$i])
        }
        Write-Host ('  {0}. [Delete ALL]' -f ($sessions.Count + 1)) -ForegroundColor Red

        $selection = Read-Host 'Delete which? (number, name, or blank to cancel)'
        if ([string]::IsNullOrWhiteSpace($selection)) {
            return
        }

        $index = 0
        $targetName = $null

        if ([int]::TryParse($selection, [ref]$index)) {
            if ($index -eq $sessions.Count + 1) {
                $confirm = Read-Host 'Delete ALL sessions? (yes to confirm)'
                if ($confirm -eq 'yes') {
                    & $script:ZellijPath kill-all-sessions --yes 2>$null
                    & $script:ZellijPath delete-all-sessions --yes --force 2>$null
                    Write-Host 'All sessions deleted.' -ForegroundColor Green
                }
                return
            }
            elseif ($index -ge 1 -and $index -le $sessions.Count) {
                $targetName = $sessions[$index - 1]
            }
        }
        elseif ($sessions -contains $selection) {
            $targetName = $selection
        }

        if ($targetName) {
            & $script:ZellijPath kill-session $targetName 2>$null
            & $script:ZellijPath delete-session $targetName --force 2>$null
            Write-Host ('Session "{0}" deleted.' -f $targetName) -ForegroundColor Green
        }
        else {
            Write-Host 'Invalid selection.' -ForegroundColor Yellow
        }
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

        if (Test-ZellijSessionExists -Name $name) {
            Write-Host ('Session "{0}" already exists. Choose Existing instead.' -f $name) -ForegroundColor Yellow
            continue
        }

        return $name
    }
}

# --- メイン ---

if (-not $env:ZELLIJ_DEFAULT_SESSION) {
    $env:ZELLIJ_DEFAULT_SESSION = 'main'
}

$defaultSession = $env:ZELLIJ_DEFAULT_SESSION

$script:launcherDone = $false

while (-not $script:launcherDone) {
    Write-Host ''
    Write-Host ('zellij launcher (default session: {0})' -f $defaultSession) -ForegroundColor Cyan
    Write-Host '  [Enter] open default session'
    Write-Host '  [e]     choose existing session'
    Write-Host '  [n]     create new session'
    Write-Host '  [d]     delete sessions'
    Write-Host '  [b]     bypass to plain PowerShell'

    $choice = Read-Host 'Selection'
    if ([string]::IsNullOrWhiteSpace($choice)) {
        $ok = Enter-ZellijSession -Name $defaultSession
        if ($ok -ne $false) { $script:launcherDone = $true }
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'e') {
        $existing = Select-ExistingSession
        if ($existing) {
            $ok = Enter-ZellijSession -Name $existing
            if ($ok -ne $false) { $script:launcherDone = $true }
        }
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'n') {
        $name = New-SessionName
        $ok = Enter-ZellijSession -Name $name
        if ($ok -ne $false) { $script:launcherDone = $true }
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'd') {
        Remove-ZellijSessions
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'b') {
        $script:launcherDone = $true
    }
    else {
        Write-Host 'Unknown selection.' -ForegroundColor Yellow
    }
}
