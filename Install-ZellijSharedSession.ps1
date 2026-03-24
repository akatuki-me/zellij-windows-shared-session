[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$SkipRegisterBrokerTask,
    [switch]$SkipStartBroker
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Normalize-LineEndings {
    param(
        [Parameter(Mandatory)]
        [string]$Text
    )

    return ($Text -replace "`r`n", "`n" -replace "`r", "`n")
}

function Convert-ToWindowsLineEndings {
    param(
        [Parameter(Mandatory)]
        [string]$Text
    )

    return ((Normalize-LineEndings -Text $Text) -replace "`n", "`r`n")
}

function Write-Utf8NoBomFile {
    param(
        [Parameter(Mandatory)]
        [string]$Path,
        [Parameter(Mandatory)]
        [string]$Content
    )

    $directory = Split-Path -Parent $Path
    if ($directory -and -not (Test-Path $directory)) {
        New-Item -ItemType Directory -Path $directory -Force | Out-Null
    }

    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($Path, (Convert-ToWindowsLineEndings -Text $Content), $utf8NoBom)
}

function Set-ManagedBlock {
    param(
        [Parameter(Mandatory)]
        [string]$Content,
        [Parameter(Mandatory)]
        [string]$ManagedBlock,
        [Parameter(Mandatory)]
        [string]$ManagedRegex,
        [string]$LegacyRegex,
        [Parameter(Mandatory)]
        [string]$LegacyBlock,
        [Parameter(Mandatory)]
        [ValidateSet('Prepend', 'Append')]
        [string]$Mode
    )

    $normalizedContent = Normalize-LineEndings -Text $Content
    $normalizedManagedBlock = Normalize-LineEndings -Text $ManagedBlock
    $normalizedLegacyBlock = Normalize-LineEndings -Text $LegacyBlock

    if ([regex]::IsMatch($normalizedContent, $ManagedRegex, [System.Text.RegularExpressions.RegexOptions]::Singleline)) {
        return [regex]::Replace(
            $normalizedContent,
            $ManagedRegex,
            [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $normalizedManagedBlock },
            [System.Text.RegularExpressions.RegexOptions]::Singleline
        )
    }

    if ($LegacyRegex -and [regex]::IsMatch($normalizedContent, $LegacyRegex, [System.Text.RegularExpressions.RegexOptions]::Singleline)) {
        return [regex]::Replace(
            $normalizedContent,
            $LegacyRegex,
            [System.Text.RegularExpressions.MatchEvaluator]{ param($match) $normalizedManagedBlock },
            [System.Text.RegularExpressions.RegexOptions]::Singleline
        )
    }

    if ($normalizedContent.Contains($normalizedLegacyBlock)) {
        return $normalizedContent.Replace($normalizedLegacyBlock, $normalizedManagedBlock)
    }

    if ($Mode -eq 'Prepend') {
        if ([string]::IsNullOrWhiteSpace($normalizedContent)) {
            return $normalizedManagedBlock
        }

        return $normalizedManagedBlock + "`n`n" + $normalizedContent.TrimStart("`n")
    }

    if ([string]::IsNullOrWhiteSpace($normalizedContent)) {
        return $normalizedManagedBlock
    }

    return $normalizedContent.TrimEnd("`n") + "`n`n" + $normalizedManagedBlock
}

$repoRoot = $PSScriptRoot
$powerShellDir = Join-Path $HOME 'Documents\PowerShell'
$configDir = Join-Path $env:APPDATA 'zellij\config'
$profilePath = Join-Path $powerShellDir 'Profile.ps1'

$deployFiles = @(
    'Enter-ZellijSession.ps1',
    'Start-ZellijBroker.ps1',
    'Register-ZellijBrokerTask.ps1'
)

$headLegacyBlock = @'
# Zellij IPC パス固定（#4870 対策: ローカル/SSH 間で GetTempPath() が異なる可能性を回避）
# ランチャー以外から zellij を手動実行しても同じ名前空間を参照させるため、Profile 最上流でセット。
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
'@

$tailLegacyBlock = @'
# SSH 経由の対話セッションかどうか判定する関数
function Test-ShouldAutoEnterZellij {
    if ($env:ZELLIJ_BYPASS -eq '1') { return $false }
    if ($env:ZELLIJ -or $env:ZELLIJ_SESSION_NAME) { return $false }
    if (-not $env:SSH_CONNECTION) { return $false }
    if ($Host.Name -ne 'ConsoleHost') { return $false }
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false }
    return $true
}

$zellijLauncher = Join-Path $HOME 'Documents\PowerShell\Enter-ZellijSession.ps1'

# Zellij ランチャーを手動で再起動するコマンド（detach 後にメニューへ戻る用）
function global:zj {
    if (-not (Test-Path $zellijLauncher)) {
        Write-Host 'Enter-ZellijSession.ps1 not found.' -ForegroundColor Red
        return
    }
    . $zellijLauncher
}

# SSH 経由の対話セッションなら自動でランチャー起動
if ((Test-Path $zellijLauncher) -and (Test-ShouldAutoEnterZellij)) {
    . $zellijLauncher
}
'@

$headManagedBlock = @'
# >>> zellij-windows-shared-session head >>>
# Zellij IPC パス固定（#4870 対策: ローカル/SSH 間で GetTempPath() が異なる可能性を回避）
# ランチャー以外から zellij を手動実行しても同じ名前空間を参照させるため、Profile 最上流でセット。
$env:ZELLIJ_SOCKET_DIR = Join-Path $HOME '.local\share\zellij'
# <<< zellij-windows-shared-session head <<<
'@

$tailManagedBlock = @'
# >>> zellij-windows-shared-session tail >>>
# SSH 経由の対話セッションかどうか判定する関数
function Test-ShouldAutoEnterZellij {
    if ($env:ZELLIJ_BYPASS -eq '1') { return $false }
    if ($env:ZELLIJ -or $env:ZELLIJ_SESSION_NAME) { return $false }
    if (-not $env:SSH_CONNECTION) { return $false }
    if ($Host.Name -ne 'ConsoleHost') { return $false }
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) { return $false }
    return $true
}

$zellijLauncher = Join-Path $HOME 'Documents\PowerShell\Enter-ZellijSession.ps1'

# Zellij ランチャーを手動で再起動するコマンド（detach 後にメニューへ戻る用）
function global:zj {
    if (-not (Test-Path $zellijLauncher)) {
        Write-Host 'Enter-ZellijSession.ps1 not found.' -ForegroundColor Red
        return
    }
    . $zellijLauncher
}

# SSH 経由の対話セッションなら自動でランチャー起動
if ((Test-Path $zellijLauncher) -and (Test-ShouldAutoEnterZellij)) {
    . $zellijLauncher
}
# <<< zellij-windows-shared-session tail <<<
'@

$headManagedRegex = [regex]::Escape('# >>> zellij-windows-shared-session head >>>') + '.*?' + [regex]::Escape('# <<< zellij-windows-shared-session head <<<')
$tailManagedRegex = [regex]::Escape('# >>> zellij-windows-shared-session tail >>>') + '.*?' + [regex]::Escape('# <<< zellij-windows-shared-session tail <<<')
$tailLegacyRegex = @'
(?ms)function Test-ShouldAutoEnterZellij \{.*?\n\}\s*\$zellijLauncher = Join-Path \$HOME 'Documents\\PowerShell\\Enter-ZellijSession\.ps1'.*?if \(\(Test-Path \$zellijLauncher\) -and \(Test-ShouldAutoEnterZellij\)\) \{.*?\n\}(?=\s*(?:#|$))
'@

foreach ($file in $deployFiles) {
    $source = Join-Path $repoRoot $file
    $destination = Join-Path $powerShellDir $file

    if (-not (Test-Path $source)) {
        throw "Required file not found: $source"
    }

    if ($PSCmdlet.ShouldProcess($destination, "Copy $file")) {
        New-Item -ItemType Directory -Path $powerShellDir -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $destination -Force
    }
}

$configSource = Join-Path $repoRoot 'config.kdl'
$configDestination = Join-Path $configDir 'config.kdl'
if ($PSCmdlet.ShouldProcess($configDestination, 'Copy config.kdl')) {
    New-Item -ItemType Directory -Path $configDir -Force | Out-Null
    Copy-Item -LiteralPath $configSource -Destination $configDestination -Force
}

$profileContent = if (Test-Path $profilePath) {
    Get-Content -Path $profilePath -Raw -Encoding UTF8
} else {
    ''
}

$profileContent = Set-ManagedBlock `
    -Content $profileContent `
    -ManagedBlock $headManagedBlock `
    -ManagedRegex $headManagedRegex `
    -LegacyBlock $headLegacyBlock `
    -Mode Prepend

$profileContent = Set-ManagedBlock `
    -Content $profileContent `
    -ManagedBlock $tailManagedBlock `
    -ManagedRegex $tailManagedRegex `
    -LegacyRegex $tailLegacyRegex `
    -LegacyBlock $tailLegacyBlock `
    -Mode Append

if ($PSCmdlet.ShouldProcess($profilePath, 'Update Profile.ps1')) {
    Write-Utf8NoBomFile -Path $profilePath -Content $profileContent
}

$registerScript = Join-Path $powerShellDir 'Register-ZellijBrokerTask.ps1'
if (-not $SkipRegisterBrokerTask) {
    if ($PSCmdlet.ShouldProcess($registerScript, 'Register broker scheduled task')) {
        & $registerScript
    }

    if (-not $SkipStartBroker) {
        if ($PSCmdlet.ShouldProcess('ZellijSessionBroker', 'Start broker scheduled task')) {
            Start-ScheduledTask -TaskName 'ZellijSessionBroker'
        }
    }
}

$wtLauncherPath = Join-Path $powerShellDir 'Enter-ZellijSession.ps1'
$wtCommandLine = ('"{0}" -NoLogo -NoExit -File "{1}"' -f 'C:\Program Files\PowerShell\7\pwsh.exe', $wtLauncherPath)
$wtSnippet = ([ordered]@{
    guid = '{325b1675-5149-49b7-a31a-d8d5718bff43}'
    name = 'PowerShell (zellij)'
    commandline = $wtCommandLine
    startingDirectory = '%USERPROFILE%'
} | ConvertTo-Json -Depth 3)

Write-Host ''
Write-Host 'Install completed.' -ForegroundColor Green
Write-Host ("Scripts deployed to: {0}" -f $powerShellDir) -ForegroundColor Cyan
Write-Host ("Profile updated: {0}" -f $profilePath) -ForegroundColor Cyan
Write-Host ("Zellij config deployed to: {0}" -f $configDestination) -ForegroundColor Cyan

if ($SkipRegisterBrokerTask) {
    Write-Host 'Broker task registration was skipped.' -ForegroundColor Yellow
}
elseif ($SkipStartBroker) {
    Write-Host 'Broker task registered, but starting it now was skipped.' -ForegroundColor Yellow
}

Write-Host ''
Write-Host 'Windows Terminal profile snippet:' -ForegroundColor Green
Write-Host $wtSnippet
