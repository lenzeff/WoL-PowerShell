# Repository notes

- `WoL/` is the reusable module (`WoL.psd1` manifest, `WoL.psm1` loader, `Public/*.ps1` commands); `CLI.ps1` is a separate interactive app and imports the module.
- Keep module functions composable: no console UI, `Read-Host`, or `exit` in `WoL/`. ARP lookup belongs only to the CLI and is Windows-only.
- `Send-MagicPacket -Wait` requires `-Target`, polls for ICMP response, and returns Boolean result(s); multiple `-Mac` and `-Target` arrays pair by position. `Get-HostOnline -Timeout` is milliseconds; `Send-MagicPacket -Timeout` is seconds.
- CLI config is `CLI.config.psd1` beside `CLI.ps1`; resolve module/config paths from `$PSScriptRoot`, not the caller's working directory. The CLI writes config as ASCII, so preserve ASCII-only PowerShell source for Windows PowerShell 5.1 compatibility.
- The manifest must contain valid manifest members only; run `Test-ModuleManifest ./WoL/WoL.psd1` after manifest edits.
- CI is defined in `.github/workflows/ci.yml`: Pester 5.7.1 on PowerShell 7 across Windows/Linux/macOS, plus Windows PowerShell 5.1 smoke checks. Tests are embedded in the workflow here-string; update them there, not in a separate test folder. To run locally, copy that here-string to `WoL.Tests.ps1` in the repository root and run `Invoke-Pester -Path ./WoL.Tests.ps1 -CI -Output Detailed`.
- Do not assert the Boolean value of `Get-HostOnline` for remote hosts: ping behavior differs across platforms. Assert its type or test explicit validation errors instead.
- `Start-CLI.bat` launches Windows PowerShell 5.1 (`powershell`), not `pwsh`.
- Do not commit or publish changes unless explicitly asked.
