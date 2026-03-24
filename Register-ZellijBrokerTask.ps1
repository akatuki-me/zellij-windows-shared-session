# Zellij Broker のタスクスケジューラ登録/解除スクリプト
# 管理者権限不要（現在のユーザーのログオン時タスク）
#
# 使い方:
#   .\Register-ZellijBrokerTask.ps1                 # 登録
#   .\Register-ZellijBrokerTask.ps1 -Unregister     # 解除

[CmdletBinding()]
param(
    [switch]$Unregister
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$taskName = 'ZellijSessionBroker'
$pwshPath = 'C:\Program Files\PowerShell\7\pwsh.exe'
$brokerScript = Join-Path $HOME 'Documents\PowerShell\Start-ZellijBroker.ps1'

if ($Unregister) {
    $existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
    if ($existing) {
        Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
        Write-Host "Task '$taskName' unregistered." -ForegroundColor Green
    }
    else {
        Write-Host "Task '$taskName' not found." -ForegroundColor Yellow
    }
    return
}

$action = New-ScheduledTaskAction `
    -Execute $pwshPath `
    -Argument "-NoProfile -WindowStyle Hidden -File `"$brokerScript`""

$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero) `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1)

$existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($existing) {
    Set-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings | Out-Null
    Write-Host "Task '$taskName' updated." -ForegroundColor Green
}
else {
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings | Out-Null
    Write-Host "Task '$taskName' registered." -ForegroundColor Green
}

Write-Host "The broker will start automatically at logon." -ForegroundColor Cyan
Write-Host "To start it now: Start-ScheduledTask -TaskName '$taskName'" -ForegroundColor Cyan
