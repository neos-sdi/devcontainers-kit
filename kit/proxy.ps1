# Publie la boite sous http://<nom>.localhost (interface) et http://api.<nom>.localhost (API).
# A lancer depuis le dossier de la boite. Peut etre relance. -Remove : retire la boite du proxy.
param([switch]$Remove)
. "$PSScriptRoot\lib\common.ps1"
$Name = Resolve-ProjectName ''
$envFile = Join-Path $Root '.env'
Assert-Docker

if ($Remove) {
    Unregister-BoxProxy $Name
    Write-Host "OK   $Name retiree du proxy"
    exit 0
}
$ui = [int](Get-EnvValue $envFile 'UI_PORT')
$api = [int](Get-EnvValue $envFile 'API_PORT')
if (Register-BoxProxy $Name $ui $api) {
    Write-Host "OK   interface http://$Name.localhost   API http://api.$Name.localhost"
}
