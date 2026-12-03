# Appels a l'API de SonarQube depuis Windows (127.0.0.1). Charge par les autres scripts de ce dossier.
# Les secrets passent dans l'en-tete ou le corps de la requete, jamais dans l'adresse.

function Invoke-Sonar([string]$Dir, [string]$Method, [string]$Api, [hashtable]$Body, [string]$User, [string]$Password) {
    $port = Get-EnvValue (Join-Path $Dir '.env') 'SONAR_PORT'
    $pair = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("${User}:$Password"))
    $request = @{ Method = $Method; Uri = "http://127.0.0.1:$port/api/$Api"; Headers = @{ Authorization = "Basic $pair" }; UseBasicParsing = $true }
    if ($Body) { $request.Body = $Body }
    return Invoke-RestMethod @request
}

# Code HTTP d'un appel (200, 401, 403...), sans exception.
function Get-SonarStatus([string]$Dir, [string]$Method, [string]$Api, [hashtable]$Body, [string]$User, [string]$Password) {
    try {
        Invoke-Sonar $Dir $Method $Api $Body $User $Password | Out-Null
        return 200
    } catch {
        if ($_.Exception.Response) { return [int]$_.Exception.Response.StatusCode }
        throw
    }
}

# Appel en administrateur (SONAR_ADMIN_PASSWORD de .env).
function Invoke-SonarAdmin([string]$Dir, [string]$Method, [string]$Api, [hashtable]$Body) {
    return Invoke-Sonar $Dir $Method $Api $Body 'admin' (Get-EnvValue (Join-Path $Dir '.env') 'SONAR_ADMIN_PASSWORD')
}
