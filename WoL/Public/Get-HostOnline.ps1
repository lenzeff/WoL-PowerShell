function Get-HostOnline {
    <#
    .SYNOPSIS
        Checks whether a target host is online by sending a ping.
    .DESCRIPTION
        Sends an ICMP echo request to the target host and returns $true if it responds.
        Returns $false on any failure (timeout, unreachable host, error).
    .PARAMETER Target
        IP address or hostname of the host to check.
    .PARAMETER Timeout
        Timeout in milliseconds for the ping request. Defaults to 800.
    .EXAMPLE
        Get-HostOnline -Target "192.0.2.20"
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Target,

        [Parameter()]
        [int]$Timeout = 800
    )

    if ($Timeout -lt 1) { throw '-Timeout must be at least 1 millisecond.' }

    $p = New-Object System.Net.NetworkInformation.Ping
    try {
        return ($p.Send($Target, $Timeout).Status -eq 'Success')
    }
    catch {
        return $false
    }
    finally {
        $p.Dispose()
    }
}
