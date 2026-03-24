# Zellij Session Creation Broker
# デスクトップセッションで常駐し、SSH 側からのセッション作成リクエストを処理する。
# SSH ログオンセッションで作成された named pipe はデスクトップからアクセスできないため、
# このブローカーがデスクトップ権限でセッションを作成し、双方向の attach を可能にする。
#
# ライフサイクル:
#   - Windows ログオン時にタスクスケジューラから自動起動（Register-ZellijBrokerTask で登録）
#   - ログオフまたは Stop-ZellijBroker で停止
#   - ブローカー停止中は SSH からの新規セッション作成が不可（attach は可能）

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

if (-not (Test-Path $RequestDir)) {
    New-Item -ItemType Directory -Path $RequestDir -Force | Out-Null
}

# 既存ブローカーの重複起動防止
if (Test-Path $pidFile) {
    $existingPid = Get-Content $pidFile -ErrorAction SilentlyContinue
    if ($existingPid -and (Get-Process -Id $existingPid -ErrorAction SilentlyContinue)) {
        Write-Host "[broker] Another broker is already running (PID $existingPid)." -ForegroundColor Yellow
        exit 1
    }
    Remove-Item $pidFile -Force
}

# PID 記録
Set-Content -Path $pidFile -Value $PID

# クリーンアップ（Ctrl+C / プロセス終了時）
$cleanupBlock = {
    $pidFile = Join-Path $HOME '.local\share\zellij\broker\broker.pid'
    if (Test-Path $pidFile) { Remove-Item $pidFile -Force -ErrorAction SilentlyContinue }
}

Register-EngineEvent -SourceIdentifier PowerShell.Exiting -Action $cleanupBlock | Out-Null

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

                # レスポンス書き込み（リクエスト元が結果を読む）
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

        Start-Sleep -Milliseconds $PollIntervalMs
    }
}
finally {
    & $cleanupBlock
    Write-Host "[broker] Broker stopped." -ForegroundColor Yellow
}
