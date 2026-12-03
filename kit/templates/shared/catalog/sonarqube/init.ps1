# SonarQube : remplace le mot de passe par defaut d'admin et exige une connexion pour tout consulter.
param([string]$Dir)
. (Join-Path $PSScriptRoot 'sonar.ps1')

$envFile = Join-Path $Dir '.env'
$pw = Get-EnvValue $envFile 'SONAR_ADMIN_PASSWORD'
if (-not $pw) {
    # Regle de SonarQube : 12 caracteres, majuscule, minuscule, chiffre et caractere special.
    $pw = "$(New-Secret)-"
    Write-Lf $envFile (Set-EnvValue (Read-Text $envFile) 'SONAR_ADMIN_PASSWORD' "'$pw'")
}
# authentication/validate repond toujours 200 : valid dit si les identifiants sont bons.
if ((Invoke-Sonar $Dir 'Get' 'authentication/validate' $null 'admin' $pw).valid) {
    # Deja fait.
} elseif ((Invoke-Sonar $Dir 'Get' 'authentication/validate' $null 'admin' 'admin').valid) {
    Invoke-Sonar $Dir 'Post' 'users/change_password' @{ login = 'admin'; previousPassword = 'admin'; password = $pw } 'admin' 'admin' | Out-Null
} else {
    throw 'SonarQube : le mot de passe admin n est ni celui de .env (SONAR_ADMIN_PASSWORD) ni celui par defaut.'
}
Invoke-SonarAdmin $Dir 'Post' 'settings/set' @{ key = 'sonar.forceAuthentication'; value = 'true' } | Out-Null
Write-Host 'OK   SonarQube : mot de passe admin change, connexion exigee'
