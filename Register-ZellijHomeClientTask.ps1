# Zellij Home Client のタスクスケジューラ登録/解除スクリプト
# ログオン時に Windows Terminal で default session に自動 attach する
# 管理者権限不要（現在のユーザーのログオン時タスク）
#
# 目的: PC home client 運用の自動化（broker の代替ではない）
# 制約: AtLogOn は初回起動のみ。WT 閉鎖時の self-heal は持たない
#
# 使い方:
#   .\Register-ZellijHomeClientTask.ps1                 # 登録
#   .\Register-ZellijHomeClientTask.ps1 -Unregister     # 解除

[CmdletBinding()]
param(
    [switch]$Unregister
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$taskName = 'ZellijHomeClient'
$wtPath = 'C:\Users\demo\AppData\Local\Microsoft\WindowsApps\wt.exe'
$pwshPath = 'C:\Program Files\PowerShell\7\pwsh.exe'
$minAttachScript = Join-Path $HOME 'Documents\PowerShell\Enter-ZellijSession-MinAttach.ps1'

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

# wt.exe 存在確認
if (-not (Test-Path $wtPath)) {
    Write-Error "wt.exe not found at '$wtPath'. Run (Get-Command wt.exe).Source to find the correct path."
    return
}

# MinAttach スクリプト存在確認
if (-not (Test-Path $minAttachScript)) {
    Write-Error "MinAttach script not found at '$minAttachScript'."
    return
}

# ラッパースクリプト: ZELLIJ_DEFAULT_SESSION=main を設定して MinAttach を呼ぶ
# タスクスケジューラ → wt.exe の多段引用符崩れを回避するため、独立スクリプトにした
$homeClientScript = Join-Path $HOME 'Documents\PowerShell\Enter-ZellijHomeClient.ps1'
if (-not (Test-Path $homeClientScript)) {
    Write-Error "Home client wrapper not found at '$homeClientScript'."
    return
}

$wtArguments = "new-tab -- `"$pwshPath`" -NoLogo -NoExit -File `"$homeClientScript`""

$action = New-ScheduledTaskAction `
    -Execute $wtPath `
    -Argument $wtArguments

$trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME

$settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -ExecutionTimeLimit ([TimeSpan]::Zero)

$existing = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($existing) {
    Set-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings | Out-Null
    Write-Host "Task '$taskName' updated." -ForegroundColor Green
}
else {
    Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings | Out-Null
    Write-Host "Task '$taskName' registered." -ForegroundColor Green
}

Write-Host "Windows Terminal will auto-attach to 'main' session at logon." -ForegroundColor Cyan
Write-Host "To start it now: Start-ScheduledTask -TaskName '$taskName'" -ForegroundColor Cyan
Write-Host "To verify: schtasks /query /tn $taskName /xml" -ForegroundColor Cyan
