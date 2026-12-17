# WoL - Wake-on-LAN module
# Imports all public functions and exports aliases.

$publicPath = Join-Path $PSScriptRoot 'Public'
Get-ChildItem -Path $publicPath -Filter '*.ps1' | ForEach-Object {
    . $_.FullName
}

New-Alias -Name 'Send-WakePacket' -Value 'Send-MagicPacket'
New-Alias -Name 'Send-WoL' -Value 'Send-MagicPacket'
New-Alias -Name 'Send-MP' -Value 'Send-MagicPacket'
