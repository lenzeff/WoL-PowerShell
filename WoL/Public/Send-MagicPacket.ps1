function Send-MagicPacket {
    <#
    .SYNOPSIS
        Sends Wake-on-LAN magic packets to target host(s).
    .DESCRIPTION
        Builds a magic packet (6 bytes of 0xFF followed by 16 repetitions of the MAC address)
        and sends it via UDP broadcast. The packet is sent Count times with a short delay
        to increase the chance of delivery.
        When -Wait is specified, the function also polls the target for a given timeout
        and returns $true if the host came online within the timeout, $false otherwise.

        Multiple MAC addresses and targets can be passed as arrays. When both are
        provided, they are paired by position.

        MAC addresses and objects with Mac/Target properties can also be piped
        to this command. Each pipeline input is processed independently.

    .PARAMETER Mac
        MAC address of the target host (e.g. "02-00-00-00-00-01" or "02:00:00:00:00:01").
        Accepts one MAC or an array of MAC addresses.
    .PARAMETER Broadcast
        Broadcast address to send the packet to (e.g. "192.0.2.255"; replace with your subnet broadcast).
    .PARAMETER LocalIp
        Local IP address to bind the UDP socket to.
    .PARAMETER Port
        UDP port to send the packet to. Defaults to 9 (discard port).
    .PARAMETER Count
        Number of times to send the packet. Defaults to 5.
    .PARAMETER Interval
        Milliseconds to wait between sends. Defaults to 500.
    .PARAMETER Target
        IP address or hostname of the host to wake. Accepts one target or an array. Required
        when -Wait is specified. Arrays are paired with -Mac by position.
    .PARAMETER Wait
        Switch. When specified, waits for the host to come online after sending the packet.
    .PARAMETER AsObject
        Returns one result object per device with packet, online, and elapsed-time details.
    .PARAMETER Timeout
        Maximum time in seconds to wait for the host to come online. Used only with -Wait.
        Defaults to 480 (8 minutes).
    .EXAMPLE
        Send-MagicPacket -Mac "02-00-00-00-00-01" -Broadcast "192.0.2.255" -LocalIp "192.0.2.10"
    .EXAMPLE
        Send-MagicPacket -Mac "02-00-00-00-00-01" -Broadcast "192.0.2.255" -LocalIp "192.0.2.10" -Target "192.0.2.20" -Wait -Timeout 60
    .EXAMPLE
        Send-MagicPacket -Mac "02-00-00-00-00-01","02-00-00-00-00-02" -Broadcast "192.0.2.255" -LocalIp "192.0.2.10"
    .EXAMPLE
        Send-MagicPacket -Mac '02-00-00-00-00-01','02-00-00-00-00-02' -Target '192.0.2.20','192.0.2.21' -Broadcast "192.0.2.255" -LocalIp "192.0.2.10" -Wait
    .EXAMPLE
        '02-00-00-00-00-01','02-00-00-00-00-02' | Send-MagicPacket -Broadcast '192.0.2.255' -LocalIp '192.0.2.10'
    .EXAMPLE
        $devices | Send-MagicPacket -Broadcast '192.0.2.255' -LocalIp '192.0.2.10' -Wait
    .EXAMPLE
        $devices | Send-MagicPacket -Broadcast '192.0.2.255' -LocalIp '192.0.2.10' -Wait -AsObject
    #>
    [CmdletBinding()]
    param(
        [Parameter(ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('MacAddress')]
        [object]$Mac,

        [Parameter()]
        [string]$Broadcast,

        [Parameter()]
        [string]$LocalIp,

        [Parameter()]
        [int]$Port = 9,

        [Parameter()]
        [int]$Count = 5,

        [Parameter()]
        [int]$Interval = 500,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [object]$Target,

        [Parameter()]
        [switch]$Wait,

        [Parameter()]
        [switch]$AsObject,

        [Parameter()]
        [int]$Timeout = 480
    )

    process {
        if ($Port -lt 1 -or $Port -gt 65535) { throw '-Port must be between 1 and 65535.' }
        if ($Count -lt 1) { throw '-Count must be at least 1.' }
        if ($Interval -lt 0) { throw '-Interval cannot be negative.' }
        if ($Wait -and $Timeout -lt 0) { throw '-Timeout cannot be negative.' }
        if ($Wait -and [string]::IsNullOrWhiteSpace([string]$Target)) { throw '-Target is required when -Wait is specified.' }

        # Normalize scalar values and arrays into per-device entries.
        $entries = @()
        $pipelineMac = $Mac
        $pipelineTarget = $Target
        if ($null -ne $pipelineMac -and $pipelineMac -isnot [string] -and $pipelineMac.PSObject.Properties['Mac']) {
            if (-not $PSBoundParameters.ContainsKey('Target') -and $pipelineMac.PSObject.Properties['Target']) {
                $pipelineTarget = $pipelineMac.Target
            }
            $pipelineMac = $pipelineMac.Mac
        }
        $macs = @($pipelineMac)
        $targets = @($pipelineTarget)

        if ($macs.Count -eq 0) {
            throw '-Mac is required.'
        }

        if ($targets.Count -gt 1 -and $targets.Count -ne $macs.Count) {
            throw 'When multiple -Target values are provided, the number of targets must match the number of -Mac values.'
        }
        if ($Wait -and $targets.Count -eq 0) {
            throw '-Target is required when -Wait is specified.'
        }

        for ($i = 0; $i -lt $macs.Count; $i++) {
            $entry = @{ Mac = $macs[$i] }
            if ($targets.Count -eq 1) {
                $entry.Target = $targets[0]
            }
            elseif ($targets.Count -gt 1) {
                $entry.Target = $targets[$i]
            }
            $entries += $entry
        }

        # Resolve broadcast/localIp/mac per entry.
        foreach ($entry in $entries) {
            if (-not $entry.Mac) {
                throw '-Mac is required.'
            }
            if (-not $entry.Broadcast) {
                $entry.Broadcast = $Broadcast
            }
            if (-not $entry.LocalIp) {
                $entry.LocalIp = $LocalIp
            }
            if (-not $entry.Broadcast) {
                throw '-Broadcast is required.'
            }
            if (-not $entry.LocalIp) {
                throw '-LocalIp is required.'
            }
            try { [void][System.Net.IPAddress]::Parse($entry.LocalIp) } catch { throw "Invalid -LocalIp address: $($entry.LocalIp)" }
            try { [void][System.Net.IPAddress]::Parse($entry.Broadcast) } catch { throw "Invalid -Broadcast address: $($entry.Broadcast)" }
        }

        foreach ($entry in $entries) {
            $packet = New-MagicPacket -Mac $entry.Mac

            $ep  = New-Object System.Net.IPEndPoint ([System.Net.IPAddress]::Parse($entry.LocalIp)), 0
            $udp = New-Object System.Net.Sockets.UdpClient $ep
            try {
                $udp.EnableBroadcast = $true
                $udp.Connect([System.Net.IPAddress]::Parse($entry.Broadcast), $Port)
                for ($sendIndex = 0; $sendIndex -lt $Count; $sendIndex++) {
                    [void]$udp.Send($packet, $packet.Length)
                    if ($Interval -gt 0 -and $sendIndex -lt ($Count - 1)) { Start-Sleep -Milliseconds $Interval }
                }
            } finally {
                $udp.Dispose()
            }

            $online = $null
            $elapsedSeconds = 0
            if ($Wait) {
                $waitTimer = [System.Diagnostics.Stopwatch]::StartNew()
                if (Get-HostOnline -Target $entry.Target) {
                    $online = $true
                }
                else {
                    $start = Get-Date
                    $online = $false
                    while ($true) {
                        $sec = [int]((Get-Date) - $start).TotalSeconds
                        if ($sec -ge $Timeout) { break }

                        if (Get-HostOnline -Target $entry.Target) {
                            $online = $true
                            break
                        }

                        Start-Sleep -Milliseconds 500
                    }
                }
                $waitTimer.Stop()
                $elapsedSeconds = [Math]::Round($waitTimer.Elapsed.TotalSeconds, 2)
            }

            if ($AsObject) {
                [pscustomobject]@{
                    Mac = [string]$entry.Mac
                    Target = $entry.Target
                    PacketSent = $true
                    Online = $online
                    ElapsedSeconds = $elapsedSeconds
                }
            }
            elseif ($Wait) {
                Write-Output $online
            }
        }
    }
}

function New-MagicPacket {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Mac
    )

    if ($Mac -notmatch '^(?:[0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}$|^[0-9a-fA-F]{12}$') {
        throw "Invalid MAC address '$Mac'. Use 12 hexadecimal digits, optionally separated by colons or hyphens."
    }
    $hex      = $Mac -replace '[-:]', ''
    $macBytes = 0..5 | ForEach-Object { [Convert]::ToByte($hex.Substring($_ * 2, 2), 16) }
    return [byte[]]((,0xFF * 6) + ($macBytes * 16))
}

