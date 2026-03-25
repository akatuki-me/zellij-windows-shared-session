# Zellij Session Creation Broker
# デスクトップセッションで常駐し、SSH 側からのセッション作成リクエストを処理する。
# SSH ログオンセッションで作成された named pipe はデスクトップからアクセスできないため、
# このブローカーがデスクトップ権限でセッションを作成し、双方向の attach を可能にする。
#
# ライフサイクル:
#   - Windows ログオン時にタスクスケジューラから自動起動（Register-ZellijBrokerTask で登録）
#   - 内部例外時は自己修復ループで自動復帰（circuit breaker 付き）
#   - ログオフまたは Stop-Process で停止
#   - ブローカー停止中は SSH からの新規セッション作成が不可（attach は可能）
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
                    $sessionName = (Get-Content $requestFile -First 1).Trim()
                    Remove-Item $requestFile -Force

                    if ($sessionName -and $sessionName -match '^[A-Za-z0-9._-]+$') {
                        Write-Host "[broker] Creating session: $sessionName" -ForegroundColor Cyan

                        & $zellijPath attach --create-background $sessionName 2>$null
                        $success = $LASTEXITCODE -eq 0

                        if ($success) {
                            Set-Content -Path $responseFile -Value "OK:$sessionName"
                            Write-Host "[broker] Session '$sessionName' created." -ForegroundColor Green
                        }
                        else {
                            Set-Content -Path $responseFile -Value "ERROR:exit code $LASTEXITCODE"
                            Write-Host "[broker] Failed to create '$sessionName': exit code $LASTEXITCODE" -ForegroundColor Red
                        }
                    }
                    else {
                        Set-Content -Path $responseFile -Value "ERROR:Invalid session name"
                        Write-Host "[broker] Invalid session name: '$sessionName'" -ForegroundColor Red
                    }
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
