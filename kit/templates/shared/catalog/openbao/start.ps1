# OpenBao est scelle a chaque redemarrage de son conteneur : descellement avec la cle de .env.
param([string]$Dir)

if ((Get-BaoState $Dir) -ne 'uninitialized') {
    Unlock-Bao $Dir
    Write-Host 'OK   OpenBao descelle'
}
