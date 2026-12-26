@{
    # Module identity
    ModuleVersion     = '26.3.35'
    GUID              = '8f3a1c2e-4b5d-4e6f-9a7b-1c2d3e4f5a6b'
    Author            = 'Lenzeff (https://github.com/lenzeff)'
    Copyright         = '(c) 2026 Lenzeff. Licensed under the MIT License.'
    Description       = 'Wake-on-LAN module: sends magic packets to wake a sleeping device over the network.'

    # Module behavior
    PowerShellVersion = '5.1'
    CompatiblePSEditions = @('Desktop', 'Core')
    ProcessorArchitecture = 'None'

    # Import / export
    RootModule        = 'WoL.psm1'
    FunctionsToExport = @(
        'Get-HostOnline',
        'Send-MagicPacket'
    )
    CmdletsToExport    = @()
    VariablesToExport  = @()
    AliasesToExport    = @(
        'Send-WakePacket',
        'Send-WoL',
        'Send-MP'
    )

    PrivateData = @{
        PSData = @{
            ProjectUri = 'https://github.com/lenzeff/WoL-PowerShell'
            LicenseUri = 'https://raw.githubusercontent.com/lenzeff/WoL-PowerShell/main/LICENSE'
            Tags = @(
                'WakeOnLAN',
                'WoL',
                'Networking',
                'PowerShell',
                'Windows',
                'Linux',
                'macOS',
                'Desktop',
                'Core'
            )
        }
    }
}
