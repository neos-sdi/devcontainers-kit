# SonarQube : projet <boite> (prive) et jeton d'analyse limite a ce projet.
param([string]$Shared, [string]$Name, [string]$CredFile)
. (Join-Path $PSScriptRoot 'sonar.ps1')

$found = Invoke-SonarAdmin $Shared 'Get' 'projects/search' @{ projects = $Name }
if (@($found.components).Count -eq 0) {
    Invoke-SonarAdmin $Shared 'Post' 'projects/create' @{ project = $Name; name = $Name; visibility = 'private' } | Out-Null
} else {
    Invoke-SonarAdmin $Shared 'Post' 'projects/update_visibility' @{ project = $Name; visibility = 'private' } | Out-Null
}
# Jeton remplace a chaque relance, comme celui d'OpenBao.
$tokenName = "box-$Name"
$tokens = Invoke-SonarAdmin $Shared 'Get' 'user_tokens/search' @{ login = 'admin' }
if (@($tokens.userTokens | Where-Object { $_.name -eq $tokenName }).Count) {
    Invoke-SonarAdmin $Shared 'Post' 'user_tokens/revoke' @{ login = 'admin'; name = $tokenName } | Out-Null
}
$token = (Invoke-SonarAdmin $Shared 'Post' 'user_tokens/generate' @{ name = $tokenName; type = 'PROJECT_ANALYSIS_TOKEN'; projectKey = $Name }).token
if ($token -cnotmatch '^[A-Za-z0-9_]{20,}$') { throw 'Jeton SonarQube illisible.' }
Write-Lf $CredFile (Set-EnvValue (Read-Text $CredFile) 'SONAR_TOKEN' "'$token'")
Write-Host "OK   SonarQube : projet $Name (prive), jeton d analyse limite a ce projet"
return @{
    Env  = [ordered]@{ SONAR_PROJECT_KEY = $Name; SONAR_TOKEN = "'$token'" }
    Yaml = @('SONAR_HOST_URL: http://sonarqube:9000', 'SONAR_PROJECT_KEY: ${SONAR_PROJECT_KEY}', 'SONAR_TOKEN: ${SONAR_TOKEN}')
}
