# Zellij Session Broker
# デスクトップセッションで常駐し、SSH 側からのセッション操作リクエストを処理する。
# SSH ログオンセッションから named pipe 経由の zellij IPC にアクセスできないため、
# このブローカーがデスクトップ権限で全操作を仲介し、双方向の操作を可能にする。
#
# リクエスト形式（create-request.txt に 1 行）:
#   list                → list-sessions 結果を返す
#   create <name>       → セッション作成（既存なら exists として OK を返す）
#   <name>              → 後方互換: create <name> と同等に扱う
#
# レスポンス形式（create-response.txt に書き込み）:
#   OK:list:<csv>       → セッション一覧（カンマ区切り、なければ空）
#   OK:create:<name>    → 新規作成成功
#   OK:exists:<name>    → 既に存在（正常扱い）
#   ERROR:<message>     → 失敗
#
# ライフサイクル:
#   - Windows ログオン時にタスクスケジューラから自動起動（Register-ZellijBrokerTask で登録）
#   - 内部例外時は自己修復ループで自動復帰（circuit breaker 付き）
#   - ログオフまたは Stop-Process で停止
#   - ブローカー停止中は SSH からのセッション操作が不可（PC 側は影響なし）
#   - ランチャーがブローカー不在を検知した場合、タスクスケジューラ経由で自動起動を試みる

[CmdletBinding()]
param(
    [string]$RequestDir = (Join-Path $HOME '.local\share\zellij\broker'),
    [int]$PollIntervalMs = 500
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
$zellijPath = Join-Path $HOME '.local\bin\zellij.exe'
$requestFile = Join-Path $RequestDir 'create-request.txt'
$responseFile = Join-Path $RequestDir 'create-response.txt'
$pidFile = Join-Path $RequestDir 'broker.pid'
$heartbeatFile = Join-Path $RequestDir 'broker.heartbeat'

if (-not (Test-Path $RequestDir)) {
    New-Item -ItemType Directory -Path $RequestDir -Force | Out-Null
}

# 既存ブローカーの重複起動防止（PID + ProcessName + heartbeat 鮮度で判定）
if (Test-Path $pidFile) {
    $existingPid = Get-Content $pidFile -ErrorAction SilentlyContinue
    $existingProc = if ($existingPid) { Get-Process -Id $existingPid -ErrorAction SilentlyContinue } else { $null }
    $isAlive = $false
    if ($existingProc -and $existingProc.ProcessName -eq 'pwsh') {
        # heartbeat が 30 秒以内に更新されていれば正常稼働中
        if (Test-Path $heartbeatFile) {
            try {
                $raw = [IO.File]::ReadAllText($heartbeatFile)
                $lastBeat = [datetime]::MinValue
                if ([datetime]::TryParse($raw, [ref]$lastBeat) -and
                    ([datetime]::UtcNow - $lastBeat).TotalSeconds -le 30) {
                    $isAlive = $true
                }
            }
            catch {
                # IO 競合 → stale 扱い
            }
        }
    }
    if ($isAlive) {
        Write-Host "[broker] Another broker is already running (PID $existingPid)." -ForegroundColor Yellow
        exit 1
    }
    Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
    Remove-Item $heartbeatFile -Force -ErrorAction SilentlyContinue
}

# PID 記録
Set-Content -Path $pidFile -Value $PID

# クリーンアップ（Ctrl+C / プロセス終了時）— $pidFile, $heartbeatFile をクロージャでキャプチャ
$cleanupPidFile = $pidFile
$cleanupHeartbeatFile = $heartbeatFile
$cleanupBlock = {
    if (Test-Path $cleanupPidFile) { Remove-Item $cleanupPidFile -Force -ErrorAction SilentlyContinue }
    if (Test-Path $cleanupHeartbeatFile) { Remove-Item $cleanupHeartbeatFile -Force -ErrorAction SilentlyContinue }
}.GetNewClosure()

Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action $cleanupBlock | Out-Null

# --- タイムアウト付き zellij 実行 ---

# zellij コマンドをタイムアウト付きで実行する。
# broker のメインループがブロックされないよう、全ての zellij 呼び出しはこれを経由する。
function Invoke-BrokerZellijCommand {
    param(
        [Parameter(Mandatory)]
        [string[]]$Arguments,
        [int]$TimeoutMs = 5000
    )

    $tmpOut = [IO.Path]::GetTempFileName()
    $tmpErr = [IO.Path]::GetTempFileName()
    try {
        $proc = Start-Process -FilePath $zellijPath `
            -ArgumentList $Arguments `
            -RedirectStandardOutput $tmpOut `
            -RedirectStandardError $tmpErr `
            -NoNewWindow -PassThru
        $exited = $proc.WaitForExit($TimeoutMs)
        if (-not $exited) {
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

# --- コマンドハンドラ ---

# list-sessions をデスクトップ権限で実行し、セッション名一覧を返す。
function Invoke-BrokerList {
    $result = Invoke-BrokerZellijCommand -Arguments @('list-sessions','--short','--no-formatting')
    if ($null -eq $result) {
        return 'ERROR:list-sessions timed out'
    }
    if ($result.ExitCode -ne 0) {
        $text = (($result.Output, $result.ErrorOutput) -join ' ').Trim()
        if ($text -match 'No active zellij sessions') {
            return 'OK:list:'
        }
        return ('ERROR:list-sessions failed (exit {0}): {1}' -f $result.ExitCode, $text)
    }
    $sessions = @($result.Output -split "\r?\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    return ('OK:list:{0}' -f ($sessions -join ','))
}

# セッションを作成する。既に存在する場合は exists として OK を返す（冪等）。
function Invoke-BrokerCreate {
    param([string]$Name)

    if (-not $Name -or $Name -notmatch '^[A-Za-z0-9._-]+$') {
        return 'ERROR:Invalid session name'
    }

    # 既存セッションの確認（desktop 権限なので list-sessions が使える）
    $listResult = Invoke-BrokerZellijCommand -Arguments @('list-sessions','--short','--no-formatting')
    $existingSessions = @()
    if ($null -ne $listResult -and $listResult.ExitCode -eq 0) {
        $existingSessions = @($listResult.Output -split "\r?\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    }

    if ($existingSessions -contains $Name) {
        Write-Host "[broker] Session '$Name' already exists." -ForegroundColor DarkYellow
        return ('OK:exists:{0}' -f $Name)
    }

    Write-Host "[broker] Creating session: $Name" -ForegroundColor Cyan
    $createResult = Invoke-BrokerZellijCommand -Arguments @('attach','--create-background',$Name) -TimeoutMs 10000
    if ($null -eq $createResult) {
        Write-Host "[broker] Create timed out for '$Name'" -ForegroundColor Red
        return 'ERROR:create timed out'
    }
    if ($createResult.ExitCode -eq 0) {
        Write-Host "[broker] Session '$Name' created." -ForegroundColor Green
        return ('OK:create:{0}' -f $Name)
    }
    else {
        Write-Host "[broker] Failed to create '$Name': exit code $($createResult.ExitCode)" -ForegroundColor Red
        return ('ERROR:create failed (exit {0})' -f $createResult.ExitCode)
    }
}

# セッションを削除する。kill-session + delete-session --force + list による verify。
# verify まで成功した場合のみ OK を返す（fail-closed）。
function Invoke-BrokerDelete {
    param([string]$Name)

    if (-not $Name -or $Name -notmatch '^[A-Za-z0-9._-]+$') {
        return 'ERROR:Invalid session name'
    }

    Write-Host "[broker] Deleting session: $Name" -ForegroundColor Cyan

    # kill-session（非存在でも exit 0 を返す場合がある）
    Invoke-BrokerZellijCommand -Arguments @('kill-session',$Name) -TimeoutMs 10000 | Out-Null

    # delete-session --force
    $deleteResult = Invoke-BrokerZellijCommand -Arguments @('delete-session',$Name,'--force') -TimeoutMs 10000
    if ($null -eq $deleteResult) {
        Write-Host "[broker] Delete timed out for '$Name'" -ForegroundColor Red
        return 'ERROR:delete timed out'
    }

    # post-delete verify: list-sessions で対象が消えたか確認
    $verifyResult = Invoke-BrokerZellijCommand -Arguments @('list-sessions','--short','--no-formatting') -TimeoutMs 5000
    if ($null -eq $verifyResult) {
        Write-Host "[broker] Delete verify timed out for '$Name'" -ForegroundColor Red
        return 'ERROR:delete verify timed out'
    }
    if ($verifyResult.ExitCode -ne 0) {
        # exit code non-zero でも "No active zellij sessions" なら空一覧 = 削除成功
        $text = (($verifyResult.Output, $verifyResult.ErrorOutput) -join ' ').Trim()
        if ($text -notmatch 'No active zellij sessions') {
            return ('ERROR:delete verify failed (exit {0})' -f $verifyResult.ExitCode)
        }
    }
    else {
        $remaining = @($verifyResult.Output -split "\r?\n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
        if ($remaining -contains $Name) {
            Write-Host "[broker] Delete verify failed: '$Name' still in runtime" -ForegroundColor Red
            return 'ERROR:delete verify failed, session still exists'
        }
    }

    Write-Host "[broker] Session '$Name' deleted." -ForegroundColor Green
    return ('OK:delete:{0}' -f $Name)
}

# 自己修復ループ（circuit breaker: 60 秒以内に 5 回クラッシュで終了）
$maxCrashes = 5
$crashWindow = [TimeSpan]::FromSeconds(60)
$recentCrashes = [System.Collections.Generic.Queue[datetime]]::new()

try {
    while ($true) {
        try {
            Write-Host "[broker] Zellij session broker started (PID $PID). Watching: $requestFile" -ForegroundColor Green

            while ($true) {
                if (Test-Path $requestFile) {
                    $rawRequest = (Get-Content $requestFile -First 1).Trim()
                    Remove-Item $requestFile -Force

                    # コマンド解析: "command arg" 形式。コマンドなしはセッション名（後方互換）
                    $command = ''
                    $arg = ''
                    if ($rawRequest -match '^(list|create|delete)\s*(.*)$') {
                        $command = $Matches[1]
                        $arg = $Matches[2].Trim()
                    }
                    else {
                        # 後方互換: セッション名だけの場合は create として扱う
                        $command = 'create'
                        $arg = $rawRequest
                    }

                    $response = switch ($command) {
                        'list'   { Invoke-BrokerList }
                        'create' { Invoke-BrokerCreate -Name $arg }
                        'delete' { Invoke-BrokerDelete -Name $arg }
                        default  { 'ERROR:Unknown command' }
                    }

                    Set-Content -Path $responseFile -Value $response
                }

                # ハートビート書き込み（ランチャーが鮮度で生存判定する）
                [IO.File]::WriteAllText($heartbeatFile, [datetime]::UtcNow.ToString('o'))

                Start-Sleep -Milliseconds $PollIntervalMs
            }
        }
        catch {
            # 連続クラッシュ判定
            $now = [datetime]::UtcNow
            $recentCrashes.Enqueue($now)
            while ($recentCrashes.Count -gt 0 -and ($now - $recentCrashes.Peek()) -gt $crashWindow) {
                $recentCrashes.Dequeue() | Out-Null
            }
            if ($recentCrashes.Count -ge $maxCrashes) {
                Write-Host "[broker] Too many crashes in $($crashWindow.TotalSeconds)s ($($recentCrashes.Count)). Giving up." -ForegroundColor Red
                break
            }

            Write-Host ("[broker] Crashed: {0}. Restarting in 3s... ({1}/{2})" -f $_, $recentCrashes.Count, $maxCrashes) -ForegroundColor Red
            Start-Sleep -Seconds 3
        }
    }
}
finally {
    & $cleanupBlock
    Write-Host "[broker] Broker stopped." -ForegroundColor Yellow
}
