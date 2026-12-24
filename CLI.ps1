# Wake-on-LAN interactive CLI.
$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
$configPath = Join-Path $root 'CLI.config.psd1'
Import-Module (Join-Path $root 'WoL') -Force

function Get-UiWidth {
    try { $width = [Console]::WindowWidth - 8 } catch { $width = 72 }
    return [Math]::Max(36, [Math]::Min(76, $width))
}

function Write-Centered {
    param([string]$Text, [ConsoleColor]$Color = [ConsoleColor]::Gray, [switch]$NoNewline)
    try { $width = [Console]::WindowWidth } catch { $width = 80 }
    $padding = [Math]::Max(0, [int][Math]::Floor(($width - $Text.Length) / 2))
    Write-Host ((' ' * $padding) + $Text) -ForegroundColor $Color -NoNewline:$NoNewline
}

function Write-ProjectHeader {
    $label = 'WoL-PowerShell by Lenzeff'
    $url = 'https://github.com/lenzeff/WoL-PowerShell'
    try { $width = [Console]::WindowWidth } catch { $width = 80 }
    $padding = [Math]::Max(0, [int][Math]::Floor(($width - $label.Length) / 2))
    $link = "$([char]27)]8;;$url$([char]27)\$label$([char]27)]8;;$([char]27)\"
    Write-Host ((' ' * $padding) + $link) -ForegroundColor Cyan
}

function Write-PanelLine {
    param([string]$Text = '', [int]$Width = (Get-UiWidth), [ConsoleColor]$Color = [ConsoleColor]::Gray)
    $inner = $Width - 2
    if ($Text.Length -gt $inner) { $Text = $Text.Substring(0, $inner) }
    $line = '|' + $Text.PadRight($inner) + '|'
    Write-Centered $line $Color
}

function Show-Section {
    param([string]$Title, [string]$Subtitle = '')
    Clear-Host
    Write-Host ''
    Write-ProjectHeader
    Write-Centered $Title White
    if ($Subtitle) { Write-Centered $Subtitle DarkGray }
    Write-Host ''
}

function Show-FormField {
    param([string]$Label, [string]$Help = '')
    $width = Get-UiWidth
    $rule = '+' + ('-' * ($width - 2)) + '+'
    Write-Centered $rule DarkCyan
    Write-PanelLine " $Label" $width White
    if ($Help) { Write-PanelLine " $Help" $width DarkGray }
    Write-Centered $rule DarkCyan
}

function Get-MacFromArp {
    param([Parameter(Mandatory = $true)][string]$Target)
    if ($env:OS -ne 'Windows_NT') { return $null }

    & ping.exe -n 1 -w 2000 $Target | Out-Null
    try {
        $neighbor = Get-NetNeighbor -IPAddress $Target -ErrorAction Stop |
            Where-Object { $_.LinkLayerAddress -and $_.State -notin @('Unreachable', 'Incomplete') } |
            Select-Object -First 1
        if ($neighbor) { return ($neighbor.LinkLayerAddress -replace ':', '-') }
    } catch { }

    for ($attempt = 0; $attempt -lt 5; $attempt++) {
        try {
            $arpOutput = & arp.exe -a $Target 2>$null
            foreach ($line in $arpOutput) {
                if ($line -match '(?<!\d)' + [regex]::Escape($Target) + '(?!\d)' -and
                    $line -match '([0-9a-fA-F]{2}(?:[:-][0-9a-fA-F]{2}){5})') {
                    return ($Matches[1] -replace ':', '-')
                }
            }
        } catch { }
        if ($attempt -lt 4) { Start-Sleep -Milliseconds 250 }
    }
    return $null
}

function Save-Config {
    $lines = @('@{', '    Devices = @(')
    foreach ($device in $script:devices) {
        $lines += '        @{'
        foreach ($key in @('Name', 'Mac', 'Broadcast', 'LocalIp', 'Port', 'Target', 'Timeout')) {
            $value = $device[$key]
            if ($null -eq $value) { continue }
            if ($value -is [bool]) { $formatted = if ($value) { '$true' } else { '$false' } }
            elseif ($value -is [int]) { $formatted = [string]$value }
            else { $formatted = "'$( ([string]$value).Replace("'", "''") )'" }
            $lines += "            $key = $formatted"
        }
        $lines += '        }'
    }
    $lines += '    )'
    $lines += '}'
    Set-Content -Path $configPath -Value $lines -Encoding UTF8
}

function Read-Device {
    param([hashtable]$Existing)
    $title = if ($Existing) { 'EDIT DEVICE' } else { 'ADD DEVICE' }
    Show-Section -Title $title -Subtitle 'Use the fields below. Press Enter to keep an existing value.'
    $d = @{}
    $nameDefault = if ($Existing) { [string]$Existing.Name } else { '' }
    Show-FormField 'DEVICE NAME' 'A short label shown in the device list'
    $namePrompt = if ($nameDefault) { "Name [$nameDefault]" } else { 'Name' }
    $d.Name = Read-Host $namePrompt
    if (-not $d.Name -and $nameDefault) { $d.Name = $nameDefault }
    if (-not $d.Name) { $d.Name = 'Device' }
    Show-FormField 'NETWORK ADDRESS' 'Enter the target IP or hostname used for status checks'
    $targetDefault = if ($Existing) { [string]$Existing.Target } else { '' }
    $targetPrompt = if ($targetDefault) { "Target [$targetDefault]" } else { 'Target' }
    $d.Target = Read-Host $targetPrompt
    if (-not $d.Target) { $d.Target = $targetDefault }
    while ([string]::IsNullOrWhiteSpace([string]$d.Target)) {
        Write-Host '  A target IP or hostname is required.' -ForegroundColor Yellow
        $d.Target = Read-Host $targetPrompt
        if (-not $d.Target) { $d.Target = $targetDefault }
    }

    $macDefault = if ($Existing) { [string]$Existing.Mac } else { '' }
    $d.Mac = $macDefault
    $windowsHost = $env:OS -eq 'Windows_NT'
    $macHelp = if ($windowsHost) { 'The device must be powered on and reachable for ARP lookup.' } else { 'ARP lookup is available only on Windows. Enter the MAC address manually.' }
    Show-FormField 'MAC ADDRESS' $macHelp
    $resolvedByArp = $false
    if ($windowsHost) {
        $tryArpDefault = if ($macDefault) { 'N' } else { 'Y' }
        $arpChoices = if ($tryArpDefault -eq 'Y') { '[Y/n]' } else { '[y/N]' }
        $arpAnswer = (Read-Host "Try ARP lookup now? $arpChoices").Trim()
        if (-not $arpAnswer) { $arpAnswer = $tryArpDefault }
        if ($arpAnswer -match '^(y|yes|a|arp)$') {
            if (-not $d.Target) { throw 'A target IP or hostname is required for ARP lookup.' }
            $resolvedMac = Get-MacFromArp -Target $d.Target
            if ($resolvedMac) {
                $d.Mac = $resolvedMac
                $resolvedByArp = $true
                Write-Host "  MAC resolved: $resolvedMac" -ForegroundColor Green
            } else {
                Write-Host '  No ARP entry found. The device must be powered on and reachable.' -ForegroundColor Yellow
            }
        }
    } elseif ($macDefault) {
        Write-Host '  Keeping the saved MAC unless changed below.' -ForegroundColor DarkGray
    }
    if (-not $resolvedByArp) {
        $macPrompt = if ($macDefault) { "MAC [$macDefault]" } else { 'MAC address' }
        $enteredMac = Read-Host $macPrompt
        if ($enteredMac) { $d.Mac = $enteredMac }
    }
    if (-not $d.Mac) { throw 'A MAC address is required. Enter it manually or resolve it via ARP on Windows while the device is on.' }

    Show-FormField 'NETWORK SETTINGS' 'Broadcast and local interface are required to send Wake-on-LAN packets'
    $broadcastDefault = if ($Existing) { [string]$Existing.Broadcast } else { '' }
    $broadcastPrompt = if ($broadcastDefault) { "Broadcast [$broadcastDefault]" } else { 'Broadcast address' }
    $d.Broadcast = Read-Host $broadcastPrompt
    if (-not $d.Broadcast) { $d.Broadcast = $broadcastDefault }
    $localIpDefault = if ($Existing) { [string]$Existing.LocalIp } else { '' }
    $localIpPrompt = if ($localIpDefault) { "Local IP [$localIpDefault]" } else { 'Local IP address' }
    $d.LocalIp = Read-Host $localIpPrompt
    if (-not $d.LocalIp) { $d.LocalIp = $localIpDefault }
    $portDefault = if ($Existing) { [string]$Existing.Port } else { '9' }
    Show-FormField 'DELIVERY OPTIONS' 'UDP port and time to wait for the host to come online'
    $portPrompt = "UDP port [$portDefault]"
    $portText = Read-Host $portPrompt
    $parsed = [long]0
    while ($true) {
        $portValue = if ($portText) { $portText.Trim() } else { $portDefault }
        if ([long]::TryParse($portValue, [ref]$parsed) -and $parsed -ge 1 -and $parsed -le 65535) { break }
        Write-Host '  Enter a number from 1 to 65535.' -ForegroundColor Yellow
        $portText = Read-Host $portPrompt
    }
    $d.Port = [int]$parsed
    $timeoutDefault = if ($Existing) { [string]$Existing.Timeout } else { '480' }
    $timeoutPrompt = "Wait timeout in seconds [$timeoutDefault]"
    $timeoutText = Read-Host $timeoutPrompt
    $parsed = [long]0
    while ($true) {
        $timeoutValue = if ($timeoutText) { $timeoutText.Trim() } else { $timeoutDefault }
        if ([long]::TryParse($timeoutValue, [ref]$parsed) -and $parsed -ge 0 -and $parsed -le 86400) { break }
        Write-Host '  Enter a whole number of seconds from 0 to 86400.' -ForegroundColor Yellow
        $timeoutText = Read-Host $timeoutPrompt
    }
    $d.Timeout = [int]$parsed
    return $d
}

function Initialize-Config {
    if (Test-Path $configPath) {
        $loaded = Import-PowerShellDataFile -Path $configPath
        if ($loaded.Devices) { $script:devices = @($loaded.Devices) }
        elseif ($loaded.Target) {
            $script:devices = @(@{ Name = 'Device'; Mac = $loaded.Mac; Broadcast = $loaded.Broadcast; LocalIp = $loaded.LocalIp; Port = $loaded.Port; Target = $loaded.Target; Timeout = $loaded.Timeout })
            Save-Config
        }
        foreach ($device in $script:devices) {
            if ($device.UseArp) {
                $device.Remove('UseArp')
                if (-not $device.Mac -and $device.Target) {
                    if ($env:OS -eq 'Windows_NT') {
                        Write-Host "Resolving MAC for $($device.Name) via ARP; the device must be on..." -ForegroundColor Cyan
                        $mac = Get-MacFromArp -Target $device.Target
                        if ($mac) {
                            $device.Mac = $mac
                            Write-Host "  MAC found: $mac" -ForegroundColor Green
                        } else {
                            Write-Host '  ARP did not find the device. Enter its MAC manually.' -ForegroundColor Yellow
                            $device.Mac = Read-Host "MAC for $($device.Name)"
                        }
                    } else {
                        Write-Host 'ARP lookup is available only on Windows. Enter the MAC manually.' -ForegroundColor Yellow
                        $device.Mac = Read-Host "MAC for $($device.Name)"
                    }
                }
            }
        }
        Save-Config
    }
    if (-not $script:devices -or $script:devices.Count -eq 0) {
        Show-Section -Title 'WELCOME' -Subtitle 'No devices configured yet. Let us add your first device.'
        $script:devices = @((Read-Device))
        Save-Config
    }
}

function Show-Menu {
    $index = 0
    $lastCheck = [DateTime]::MinValue
    $online = $false
    $arrowMode = $false
    $selectedAction = 0
    while ($true) {
        $device = $script:devices[$index]
        if (((Get-Date) - $lastCheck).TotalSeconds -ge 30) {
            $online = [bool](Get-HostOnline -Target $device.Target)
            $lastCheck = Get-Date
        }
        Clear-Host
        $width = Get-UiWidth
        $rule = '+' + ('-' * ($width - 2)) + '+'
        Write-Host ''
        Write-ProjectHeader
        Write-Host ''
        Write-Centered $rule DarkCyan
        Write-PanelLine " DEVICE  $($device.Name)  [$($index + 1)/$($script:devices.Count)]" $width White
        Write-PanelLine " ADDRESS $($device.Target)" $width
        Write-PanelLine " MAC     $($device.Mac)" $width
        $checkText = if ($lastCheck -eq [DateTime]::MinValue) { 'Checking...' } else { $lastCheck.ToString('HH:mm:ss') }
        Write-PanelLine " CHECKED $checkText" $width DarkGray
        Write-PanelLine '' $width
        $statusText = if ($online) { '[+] ONLINE' } else { '[!] OFFLINE / NOT RESPONDING' }
        $statusColor = if ($online) { [ConsoleColor]::Green } else { [ConsoleColor]::Yellow }
        Write-PanelLine " STATUS  $statusText" $width $statusColor
        Write-Centered $rule DarkCyan
        Write-Host ''
        $actions = @(
            @{ Key = '1'; Label = 'Wake device' },
            @{ Key = '2'; Label = 'Add device' },
            @{ Key = '3'; Label = 'Edit device' },
            @{ Key = '4'; Label = 'Delete device' }
        )
        if ($script:devices.Count -gt 1) { $actions += @{ Key = '5'; Label = 'Switch device' } }
        $actions += @{ Key = '0'; Label = 'Exit' }
        if ($selectedAction -ge $actions.Count) { $selectedAction = $actions.Count - 1 }
        Write-Centered 'ACTIONS' DarkGray
        Write-Host ''
        for ($actionIndex = 0; $actionIndex -lt $actions.Count; $actionIndex++) {
            $action = $actions[$actionIndex]
            if ($arrowMode -and $actionIndex -eq $selectedAction) {
                Write-Centered (">  $($action.Label)  <") Cyan
            } elseif ($arrowMode) {
                Write-Centered "   $($action.Label)" DarkGray
            } else {
                Write-Centered " [$($action.Key)]  $($action.Label)" Gray
            }
        }
        Write-Host ''
        if ($arrowMode) {
            $navHint = if ($script:devices.Count -gt 1) { 'Up/Down: action  Left/Right: device  Enter: select  A: number mode' } else { 'Up/Down: action  Enter: select  A: number mode' }
            Write-Centered $navHint DarkGray
        } else {
            Write-Centered 'Keys: 1-4, 0' DarkGray
            if ($script:devices.Count -gt 1) { Write-Centered '5: switch device' DarkGray }
            Write-Centered 'A: arrow mode  |  Status refreshes every 30 seconds' DarkGray
            Write-Centered 'Choice: ' Cyan -NoNewline
        }
        $choice = ''
        $refreshMenu = $false
        $redrawMenu = $false
        while (-not $refreshMenu) {
            if ([Console]::KeyAvailable) {
                $key = [Console]::ReadKey($true)
                if ($key.KeyChar -match '^[aA]$') {
                    $arrowMode = -not $arrowMode
                    $redrawMenu = $true
                    break
                } elseif ($arrowMode -and $key.Key -eq [ConsoleKey]::UpArrow) {
                    $selectedAction = ($selectedAction - 1 + $actions.Count) % $actions.Count
                    $redrawMenu = $true
                    break
                } elseif ($arrowMode -and $key.Key -eq [ConsoleKey]::DownArrow) {
                    $selectedAction = ($selectedAction + 1) % $actions.Count
                    $redrawMenu = $true
                    break
                } elseif ($arrowMode -and ($key.Key -eq [ConsoleKey]::LeftArrow -or $key.Key -eq [ConsoleKey]::RightArrow)) {
                    if ($script:devices.Count -gt 1) {
                        $delta = if ($key.Key -eq [ConsoleKey]::RightArrow) { 1 } else { -1 }
                        $index = ($index + $delta + $script:devices.Count) % $script:devices.Count
                        $lastCheck = [DateTime]::MinValue
                    }
                    $redrawMenu = $true
                    break
                } elseif ($key.Key -eq [ConsoleKey]::Enter) {
                    if ($arrowMode) { $choice = $actions[$selectedAction].Key }
                    else { Write-Host ''; $choice = $choice.Trim() }
                    break
                } elseif (-not $arrowMode -and $key.Key -eq [ConsoleKey]::Backspace) {
                    if ($choice.Length -gt 0) {
                        $choice = $choice.Substring(0, $choice.Length - 1)
                        Write-Host "`b `b" -NoNewline
                    }
                } elseif (-not $arrowMode -and $key.KeyChar -match '^[0-5]$') {
                    $choice += $key.KeyChar
                    Write-Host $key.KeyChar -NoNewline
                }
            } else {
                Start-Sleep -Milliseconds 200
                if (((Get-Date) - $lastCheck).TotalSeconds -ge 30) { $refreshMenu = $true }
            }
        }
        if ($refreshMenu) { continue }
        if ($redrawMenu) { continue }
        switch ($choice) {
            '1' {
                $result = Send-MagicPacket -Target $device.Target -Mac $device.Mac -Broadcast $device.Broadcast -LocalIp $device.LocalIp -Port $device.Port -Wait -Timeout $device.Timeout
                Show-Section -Title 'WAKE RESULT'
                if ($result) { Write-Centered 'Device is online.' Green }
                else { Write-Centered "No response within $($device.Timeout) seconds." Yellow }
                Write-Host ''
                Write-Centered 'Press Enter to return to the menu' DarkGray
                Read-Host | Out-Null
                $lastCheck = [DateTime]::MinValue
            }
            '2' { $script:devices += (Read-Device); Save-Config; $index = $script:devices.Count - 1; $lastCheck = [DateTime]::MinValue }
            '3' { $script:devices[$index] = Read-Device -Existing $device; Save-Config; $lastCheck = [DateTime]::MinValue }
            '4' {
                if ($script:devices.Count -gt 1) { $script:devices = @($script:devices | Where-Object { $_ -ne $device }); $index = [Math]::Min($index, $script:devices.Count - 1); Save-Config; $lastCheck = [DateTime]::MinValue }
                else { Show-Section -Title 'ACTION NOT AVAILABLE'; Write-Centered 'Add another device before deleting this one.' Yellow; Start-Sleep -Seconds 2 }
            }
            '5' { if ($script:devices.Count -gt 1) { $index = ($index + 1) % $script:devices.Count; $lastCheck = [DateTime]::MinValue } }
            '0' { Clear-Host; return }
            default { Show-Section -Title 'INVALID CHOICE'; Write-Centered 'Choose a displayed action key.' Yellow; Start-Sleep -Seconds 1 }
        }
    }
}

$script:devices = @()
Initialize-Config
Show-Menu
