# Le jeton de la boite est valide, mais n'administre rien et ne voit pas les autres projets.
param([string]$Shared, [string]$Name, [string]$CredFile)
. (Join-Path $PSScriptRoot 'sonar.ps1')

$token = Get-EnvValue $CredFile 'SONAR_TOKEN'
if (-not (Invoke-Sonar $Shared 'Get' 'authentication/validate' $null $token '').valid) { throw 'SonarQube : jeton de la boite refuse.' }
$admin = Get-SonarStatus $Shared 'Get' 'system/info' $null $token ''
if ($admin -ne 403) { throw "SonarQube : le jeton de la boite atteint l administration (code $admin)." }
$create = Get-SonarStatus $Shared 'Post' 'projects/create' @{ project = "$Name-kit-controle"; name = 'controle' } $token ''
if ($create -ne 403) { throw "SonarQube : le jeton de la boite cree des projets (code $create)." }
return "SonarQube : le jeton n analyse que le projet $Name"
