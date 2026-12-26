# WoL-PowerShell

A small PowerShell module and interactive console application for sending Wake-on-LAN (WoL) magic packets. The module is the reusable library; the CLI is an optional interface for managing a list of devices.

> **Example addresses are placeholders.** `192.0.2.0/24` is reserved for documentation and will not work on a real network. Replace the example IP addresses and subnet broadcast address with values from your own network. The example MAC addresses beginning with `02-00-00` are fictional.

## Features

- Builds the standard WoL payload: six `FF` bytes followed by the target MAC repeated 16 times.
- Sends UDP broadcast packets; the broadcast address and local interface address are supplied by the caller.
- Optionally polls a target with ICMP ping and returns whether it responds.
- Supports sending to multiple MAC addresses in one call.
- Includes a separate interactive CLI with saved device profiles.
- ARP-based MAC lookup is available **only in the Windows CLI**. On macOS and Linux, enter the MAC manually.
- PowerShell 5.1 and PowerShell 7+ are supported. The CLI launcher `.bat` file is for Windows.

## Requirements and network notes

- PowerShell 5.1 or later (PowerShell 7+ recommended).
- The sending computer and target network must allow UDP broadcasts. Routers commonly block broadcasts between subnets; WoL over the internet usually requires additional network configuration.
- WoL must be enabled in the target computer's firmware/UEFI and network adapter settings. Some devices support waking only from a powered-off or sleep state under specific conditions.
- For `-Wait`, the target must answer ICMP echo requests. A machine can wake successfully but still report offline if ping is blocked or the host is slow to start.
- Use a stable/reserved target IP when you rely on status checks or `-Wait`. See [CLI limitations](#cli-usage) if the address changes frequently.

## Installation

The `WoL` module is available in the [PowerShell Gallery](https://www.powershellgallery.com/packages/WoL). Install it for your current user with:

```powershell
Install-Module -Name WoL -Scope CurrentUser
```

Then import it into your session:

```powershell
Import-Module WoL
```

Alternatively, clone or download this repository, then import the module from the repository root:

```powershell
Import-Module ./WoL
```

To install for the current Windows user, copy the module folder into the PowerShell modules directory:

```powershell
Copy-Item -Recurse ./WoL "$HOME/Documents/PowerShell/Modules/WoL"
Import-Module WoL
```

## Module usage

### Check whether a host responds to ping

```powershell
Get-HostOnline -Target '192.0.2.20'
Get-HostOnline -Target '192.0.2.20' -Timeout 1500
```

Returns `[bool]`. `True` means an ICMP echo reply was received; `False` means no successful reply was observed. It does not prove that a host is powered off.

### Send a magic packet

Replace the documentation-only addresses below with your real MAC, local interface IP, and subnet broadcast address:

```powershell
Send-MagicPacket `
    -Mac '02-00-00-00-00-01' `
    -Broadcast '192.0.2.255' `
    -LocalIp '192.0.2.10'
```

Wait up to 60 seconds for a ping response after sending:

```powershell
$online = Send-MagicPacket `
    -Mac '02-00-00-00-00-01' `
    -Broadcast '192.0.2.255' `
    -LocalIp '192.0.2.10' `
    -Target '192.0.2.20' `
    -Wait `
    -Timeout 60

if ($online) { 'Host responded to ping' } else { 'No ping response before timeout' }
```

Send packets to multiple devices. When multiple targets are supplied, each target is paired with the MAC at the same position:

```powershell
Send-MagicPacket `
    -Mac '02-00-00-00-00-01', '02-00-00-00-00-02' `
    -Target '192.0.2.20', '192.0.2.21' `
    -Broadcast '192.0.2.255' `
    -LocalIp '192.0.2.10' `
    -Wait `
    -Timeout 90
```

The command returns one Boolean result per target when `-Wait` is used. If one `-Target` is supplied with multiple MACs, that target is used for each MAC. `-Target` is not needed unless `-Wait` is specified.

You can also pipe MAC address strings to the command:

```powershell
@('02-00-00-00-00-01', '02-00-00-00-00-02') |
    Send-MagicPacket -Broadcast '192.0.2.255' -LocalIp '192.0.2.10'
```

Or pipe objects with `Mac` and `Target` properties. Each object is processed independently; with `-Wait`, the command returns one Boolean for each object:

```powershell
$devices = @(
    [pscustomobject]@{ Mac = '02-00-00-00-00-01'; Target = '192.0.2.20' },
    [pscustomobject]@{ Mac = '02-00-00-00-00-02'; Target = '192.0.2.21' }
)

$devices | Send-MagicPacket -Broadcast '192.0.2.255' -LocalIp '192.0.2.10' -Wait -Timeout 60
```

Add `-AsObject` to receive a result object for each device instead of a Boolean. The object includes `Mac`, `Target`, `PacketSent`, `Online`, and `ElapsedSeconds`. `Online` is `$null` if `-Wait` is not used.

```powershell
$results = $devices | Send-MagicPacket -Broadcast '192.0.2.255' -LocalIp '192.0.2.10' -Wait -Timeout 60 -AsObject
$results | Where-Object { $_.Online } | Export-Csv ./wake-results.csv -NoTypeInformation
```

### Exported commands and aliases

| Command | Purpose |
| --- | --- |
| `Get-HostOnline` | Checks whether a host responds to ICMP ping. |
| `Send-MagicPacket` | Sends one or more WoL packets; optionally waits for ping response. |
| `Send-WakePacket` | Alias for `Send-MagicPacket`. |
| `Send-WoL` | Alias for `Send-MagicPacket`. |
| `Send-MP` | Alias for `Send-MagicPacket`. |

### `Get-HostOnline` parameters

| Parameter | Type | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `-Target` | `string` | Yes | — | IP address or hostname to ping. |
| `-Timeout` | `int` | No | `800` | Ping timeout in milliseconds; must be at least 1. |

Example:

```powershell
Get-HostOnline -Target '192.0.2.20' -Timeout 1200
```

### `Send-MagicPacket` parameters

| Parameter | Type | Required | Default | Description |
| --- | --- | --- | --- | --- |
| `-Mac` | `object` (one MAC, array, or pipeline input) | Yes | — | Target MAC address(es), 12 hexadecimal digits; colon or hyphen separators are accepted. Accepts pipeline strings or objects with a `Mac` property. `-MacAddress` is also available as a parameter alias. |
| `-Broadcast` | `string` | Yes | — | UDP destination broadcast address for the subnet. |
| `-LocalIp` | `string` | Yes | — | Local IP address to bind the UDP socket to; select the interface on the target LAN. |
| `-Port` | `int` | No | `9` | UDP destination port, from 1 to 65535. |
| `-Count` | `int` | No | `5` | Number of packets per MAC; must be at least 1. |
| `-Interval` | `int` | No | `500` | Delay in milliseconds between packet sends; must not be negative. |
| `-Target` | `object` (one target, array, or pipeline property) | Required with `-Wait` | — | Target IP/hostname to ping after sending. Arrays pair positionally with `-Mac`; pipeline objects can provide a `Target` property. |
| `-Wait` | `switch` | No | Off | Polls the target after sending and emits a Boolean result. Requires `-Target`. |
| `-AsObject` | `switch` | No | Off | Returns a result object per device with `Mac`, `Target`, `PacketSent`, `Online`, and `ElapsedSeconds`. `Online` is `$null` without `-Wait`. |
| `-Timeout` | `int` | No | `480` seconds | Maximum wait duration when `-Wait` is used. |

`-Mac`, `-Broadcast`, and `-LocalIp` are the three required inputs for sending a packet. `-Target` is conditionally required only when `-Wait` is present. The timeout is in seconds here, unlike `Get-HostOnline -Timeout`, which is in milliseconds.

## CLI usage

Start the interactive device manager from the repository folder:

```powershell
./CLI.ps1
```

On Windows, you can also launch it by double-clicking `Start-CLI.bat`. The CLI imports the module, stores its configuration alongside `CLI.ps1` in `CLI.config.psd1`, and creates an initial device profile if none exists.

### Device profile fields

| Field | Purpose |
| --- | --- |
| Name | Label displayed in the menu. |
| Target | IP address or hostname used for ping status and wake wait. |
| MAC | Network adapter MAC address used in the magic packet. |
| Broadcast | Broadcast address for the target subnet. |
| Local IP | Local interface address on the subnet from which to send. |
| Port | UDP port (default `9`). |
| Timeout | How long, in seconds, to wait for the target after waking (default `480`). |

The menu checks status every 30 seconds. It supports waking, adding, editing, deleting, and switching between devices. Use the number keys or press `A` to toggle arrow-key navigation. Windows setup can try ARP lookup for a MAC; the target must be on and reachable for that lookup. Other platforms require manual MAC entry. When editing, pressing Enter keeps the current value.

### Important: changing target addresses

The CLI's status display and wake-and-wait operation depend on the configured `Target` address. **Using the CLI is not recommended when a device's IP address changes frequently or is not reserved.** The saved target can become stale, so status checks and `-Wait` may monitor the wrong address or fail even though the magic packet was sent to the correct MAC.

Assign the device a DHCP reservation (preferred) or a static IP and update `Target` when its address changes. WoL itself uses the MAC in the packet, but the CLI's online check requires a current IP/hostname. A DNS hostname can be used if it reliably resolves to the device's current address.

Example configuration structure (replace all values with your own; the IPs are documentation-only):

```powershell
@{
    Devices = @(
        @{
            Name      = 'Office PC'
            Mac       = '02-00-00-00-00-01'
            Broadcast = '192.0.2.255'
            LocalIp   = '192.0.2.10'
            Port      = 9
            Target    = '192.0.2.20'
            Timeout   = 480
        }
    )
}
```

## Testing

GitHub Actions runs the Pester tests on Windows, Linux, and macOS. Tests are defined inline in `.github/workflows/ci.yml`; there is no checked-in test script. To run locally, copy the Pester here-string from that workflow to `WoL.Tests.ps1`, then run:

```powershell
Invoke-Pester -Path ./WoL.Tests.ps1 -Output Detailed
```

## License

MIT. See [LICENSE](LICENSE).
