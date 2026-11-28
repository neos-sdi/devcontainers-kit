# Cree le dossier dev-infra et y demarre le conteneur transverse SQL Server. Une fois par poste.
# Peut etre relance : le mot de passe sa et les donnees existants sont gardes.
param(
    # Dossier a creer (ou a reprendre). Hors de tout depot Git.
    [string]$Path = (Join-Path $env:USERPROFILE 'dev-infra'),
    # Prefixe des noms Docker du conteneur SQL (projet Compose, volume, reseau).
    [string]$InfraName = 'transverse',
    # Port SQL sur Windows (127.0.0.1 seulement). 0 : premier port libre a partir de 14333.
    [int]$SqlPort = 0
)
. "$PSScriptRoot\kit\lib\common.ps1"

$marker = '.dev-infra-v2'
$Path = [IO.Path]::GetFullPath($Path)
$Root = $Path
$sqlDir = Join-Path $Path 'transverse'
$envFile = Join-Path $sqlDir '.env'

Write-Host '1/5 Prerequis'
if ($InfraName -cnotmatch '^[a-z][a-z0-9-]{1,29}$') { throw 'InfraName : 2 a 30 minuscules, chiffres ou tirets, en commencant par une lettre.' }
$parent = Split-Path -Parent $Path
if (-not $parent -or -not (Test-Path $parent -PathType Container)) { throw "Le dossier parent n existe pas : $parent" }
# Un depot Git n'est accepte que s'il ignore les secrets du kit (.gitignore de dev-infra, ecrit a l'etape 2).
$gitRoot = Get-GitRoot $Path
$exposed = @(Get-GitExposedFiles $gitRoot (Get-DevInfraSecretSamples $Path))
if ($exposed.Count) {
    throw ("$gitRoot est un depot Git qui n ignore pas les secrets du kit : $($exposed -join ', '). " +
        'Choisissez un dossier hors de Git, ou, si ce dossier est dev-infra lui-meme, copiez-y kit\lib\dev-infra.gitignore sous le nom .gitignore.')
}
if ($gitRoot) { Write-Host "OK   depot Git $gitRoot : les secrets y sont ignores" }
if ((Test-Path $Path) -and -not (Test-Path (Join-Path $Path $marker))) {
    if (@(Get-ChildItem -Force $Path).Count -gt 0) { throw "$Path existe et n a pas ete cree par ce kit : choisissez un dossier vide ou nouveau." }
}
Assert-Docker

$resume = Test-Path $envFile
if ($resume) {
    $InfraName = Get-EnvValue $envFile 'INFRA_NAME'
    $SqlPort = [int](Get-EnvValue $envFile 'SQL_PORT')
    Write-Host "Reprise de l installation existante : $InfraName, port $SqlPort."
} else {
    # Un ancien volume garderait un autre mot de passe sa ; un ancien projet Compose melangerait les conteneurs.
    if (@(docker volume ls --format '{{.Name}}') -contains "$InfraName-sql-data") {
        throw "Le volume $InfraName-sql-data existe deja dans Docker : choisissez un autre -InfraName."
    }
    if (@(docker ps -aq --filter "label=com.docker.compose.project=$InfraName").Count -gt 0) {
        throw "Des conteneurs du projet Docker $InfraName existent deja : choisissez un autre -InfraName."
    }
    if ($SqlPort -eq 0) { $SqlPort = Get-FreePort 14333 } else { Assert-PortFree $SqlPort }
    Write-Host "OK   nom Docker : $InfraName, port SQL : 127.0.0.1:$SqlPort"
}

Write-Host '2/5 Copie du kit'
New-Item -ItemType Directory -Force -Path $Path | Out-Null
# Les scripts et modeles sont rafraichis ; .env et networks\<projet>.yaml ne sont jamais dans le kit, donc gardes.
Copy-Item -Recurse -Force -Path (Join-Path $PSScriptRoot 'kit\*') -Destination $Path
Copy-Item -Force -Path (Join-Path $PSScriptRoot 'README.md') -Destination $Path
Write-Lf (Join-Path $Path $marker) "Cree par init.ps1 (kit dev-infra v2). Ne pas supprimer.`n"
# .gitignore pret pour un depot Git prive ; jamais remplace, pour garder vos ajouts.
$gitIgnore = Join-Path $Path '.gitignore'
if (-not (Test-Path $gitIgnore)) { Write-Lf $gitIgnore (Read-Text (Join-Path $PSScriptRoot 'kit\lib\dev-infra.gitignore')) }
Write-Host "OK   $Path"

Write-Host '3/5 Mot de passe sa'
if ($resume) {
    Write-Host 'OK   garde (transverse\.env)'
} else {
    $text = (Read-Text (Join-Path $sqlDir '.env.example')).
        Replace('__INFRA_NAME__', $InfraName).
        Replace('__SQL_PORT__', "$SqlPort").
        Replace('__GENERE__', (New-Secret))
    $text = $text -replace '(?m)^# Modele.*\r?\n', "# Genere par init.ps1. Ne jamais versionner ce fichier.`n"
    Write-Lf $envFile $text
    Remove-Variable text
    Write-Host 'OK   genere dans transverse\.env (jamais affiche)'
}

Write-Host '4/5 Demarrage de SQL Server (premiere fois : telechargement de l image, quelques minutes)'
Invoke-Checked $sqlDir { docker compose up -d --wait --wait-timeout 300 } 'SQL Server n a pas demarre. Details : docker compose logs sql   (depuis transverse). Puis relancez init.ps1.'

Write-Host '5/5 Controles'
Push-Location $sqlDir
try {
    $version = docker compose exec -T sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -h -1 -Q "SET NOCOUNT ON; SELECT CAST(SERVERPROPERTY('ProductVersion') AS varchar(30)) + ' ' + CAST(SERVERPROPERTY('Edition') AS varchar(60))"
    if ($LASTEXITCODE -ne 0) { throw 'SQL Server ne repond pas a une requete.' }
    Write-Host "OK   requete SQL : $(@($version | Where-Object { $_.Trim() })[0].Trim())"

    $bindings = @(docker compose port sql 1433)
    if ($LASTEXITCODE -ne 0 -or $bindings.Count -eq 0) { throw 'Port SQL introuvable.' }
    foreach ($binding in $bindings) {
        if ($binding -notmatch '^127\.0\.0\.1:') { throw "Port SQL ouvert au-dela de ce poste : $binding. Arretez : docker compose stop   (depuis transverse)" }
    }
    Write-Host "OK   port limite a ce poste : $($bindings -join ', ')"
} finally {
    Pop-Location
}
$client = New-Object Net.Sockets.TcpClient
try {
    $client.Connect('127.0.0.1', $SqlPort)
    Write-Host "OK   joignable depuis Windows : 127.0.0.1,$SqlPort"
} catch {
    throw "SQL Server ne repond pas sur 127.0.0.1:$SqlPort depuis Windows."
} finally {
    $client.Dispose()
}

Write-Host ''
Write-Host 'SQL Server est pret.'
Write-Host "  SSMS ou Azure Data Studio : serveur 127.0.0.1,$SqlPort   compte sa   chiffrement : faire confiance au certificat"
Write-Host "  Mot de passe sa : dans $envFile  (copiez-le dans votre gestionnaire de mots de passe)"
Write-Host "Suite : depuis $Path, creez une base : create_db.ps1 -Name monprojet"
