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
    $pidFile = Join-Path $brokerDir 'broker.pid'

    # ブローカー生存チェック
    $brokerAlive = $false
    if (Test-Path $pidFile) {
        $brokerPid = Get-Content $pidFile -ErrorAction SilentlyContinue
        if ($brokerPid -and (Get-Process -Id $brokerPid -ErrorAction SilentlyContinue)) {
            $brokerAlive = $true
        }
    }

    if (-not $brokerAlive) {
        Write-Host 'Session broker is not running. Cannot create sessions from SSH.' -ForegroundColor Red
        Write-Host 'Start the broker on PC: pwsh -File Documents\PowerShell\Start-ZellijBroker.ps1' -ForegroundColor Yellow
        return $false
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

    if ($response -like 'OK:*') {
        return $true
    }
    else {
        Write-Host ('Broker error: {0}' -f $response) -ForegroundColor Red
        return $false
    }
}

function Enter-ZellijSession {
    param(
        [Parameter(Mandatory)]
        [string]$Name
    )

    # SSH 経由で既存セッションがない場合、ブローカー経由でデスクトップ権限で作成する
    $sessionExists = Test-ZellijSessionExists -Name $Name
    if (-not $sessionExists -and $env:SSH_CONNECTION) {
        $created = Request-BrokerCreateSession -Name $Name
        if (-not $created) {
            Write-Host 'Falling back to direct creation (attach from PC may not work).' -ForegroundColor Yellow
        }
        # ブローカー作成後またはフォールバック、どちらでも attach を試みる
    }

    # --create: 存在すれば attach、なければ作成して attach
    & $script:ZellijPath attach --create $Name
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
        Enter-ZellijSession -Name $defaultSession
        $script:launcherDone = $true
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'e') {
        $existing = Select-ExistingSession
        if ($existing) {
            Enter-ZellijSession -Name $existing
            $script:launcherDone = $true
        }
    }
    elseif ($choice.Trim().ToLowerInvariant() -eq 'n') {
        $name = New-SessionName
        Enter-ZellijSession -Name $name
        $script:launcherDone = $true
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
