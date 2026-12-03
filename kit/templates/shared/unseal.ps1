# Demarre les services partages et descelle OpenBao. A lancer apres un redemarrage de Docker Desktop ou du PC.
. "$PSScriptRoot\lib\common.ps1"
. "$PSScriptRoot\lib\shared.ps1"

Assert-Docker
Invoke-Checked $Root { docker compose up -d --wait --wait-timeout 900 } 'Les services partages ne demarrent pas. Details : docker compose logs'
Start-SharedHooks $Root
Write-Host 'Services partages prets.'
