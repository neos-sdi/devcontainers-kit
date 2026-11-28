# Cree et demarre la boite applicative d'un projet dans dev-infra\<nom>, reliee a sa base SQL s'il y en a une.
# Sans base creee par create_db.ps1, la boite est creee sans acces a SQL Server.
# Peut etre relance : les fichiers et volumes existants sont gardes.
param(
    [Parameter(Mandatory = $true)][string]$Name,
    # Base creee par create_db.ps1. Par defaut : le nom du projet. Absente : boite sans base.
    [string]$Database = '',
    # Domaine Git a ouvrir pour cloner a la main : none, github (github.com) ou azure (dev.azure.com).
    [ValidateSet('none', 'github', 'azure')][string]$Git = 'none',
    # Ports sur Windows (127.0.0.1). 0 : premier port libre a partir de 4200 et 5075.
    [int]$UiPort = 0,
    [int]$ApiPort = 0,
    # Pour vscode\launch.json et tasks.json, a copier dans le depot apres le clone.
    [string]$ApiProject = 'MonProjet.Api',
    [string]$UiFolder = 'mon-ui'
)
. "$PSScriptRoot\lib\common.ps1"

Assert-ProjectName $Name
if (-not $Database) { $Database = $Name }
Assert-ProjectName $Database
foreach ($value in $ApiProject, $UiFolder) {
    if ($value -cnotmatch '^[A-Za-z0-9][A-Za-z0-9._-]*$') { throw "Valeur non autorisee : $value" }
}
$project = Join-Path $Root $Name
$envFile = Join-Path $project '.env'
$sqlDir = Join-Path $Root 'transverse'
$sqlEnv = Join-Path $sqlDir '.env'
$dbFile = Join-Path $sqlDir "databases\$Database.env"

Write-Host '1/5 Prerequis'
if (-not (Test-Path $sqlEnv)) { throw 'transverse\.env absent : lancez d abord init.ps1.' }
Assert-Docker
$resume = Test-Path $envFile
if ($resume) {
    Write-Host "Reprise : $Name\.env existe, ses reglages sont gardes (-Git, ports et noms ignores)."
    $Database = Get-EnvValue $envFile 'DB_NAME'
    $hasDb = [bool]$Database
} else {
    $hasDb = Test-Path $dbFile
    if (-not $hasDb) { Write-Host "Pas de base $Database (transverse\databases\$Database.env absent) : boite sans base SQL." -ForegroundColor Yellow }
    if (Test-Path $project) { throw "Le dossier $Name existe sans .env (creation interrompue ?) : supprimez-le, puis relancez." }
    $taken = @(docker volume ls --format '{{.Name}}') + @(docker network ls --format '{{.Name}}')
    foreach ($item in "$Name-code", "$Name-home", "$Name-outside", "dev-$Name") {
        if ($taken -contains $item) { throw "$item existe deja dans Docker (reste d un ancien projet ?) : choisissez un autre nom." }
    }
    if (@(docker ps -aq --filter "label=com.docker.compose.project=$Name-dev").Count -gt 0) {
        throw "Des conteneurs du projet Docker $Name-dev existent deja : choisissez un autre nom."
    }
    if ($hasDb) {
        foreach ($other in @(Get-ChildItem (Join-Path $Root '*\.env') -ErrorAction SilentlyContinue)) {
            if ((Get-EnvValue $other.FullName 'DB_NAME') -ceq $Database) { throw "La base $Database sert deja a la boite $(Split-Path -Leaf $other.DirectoryName)." }
        }
    }
    if ($UiPort -eq 0) { $UiPort = Get-FreePort 4200 } else { Assert-PortFree $UiPort }
    if ($ApiPort -eq 0) { $ApiPort = Get-FreePort 5075 } else { Assert-PortFree $ApiPort }
    if ($UiPort -eq $ApiPort) { throw 'UiPort et ApiPort doivent etre differents.' }
    $dbLabel = if ($hasDb) { "base $Database" } else { 'sans base' }
    Write-Host "OK   $dbLabel, ports $UiPort (interface) et $ApiPort (API)"
}

Write-Host '2/5 Fichiers du projet'
if ($resume) {
    Write-Host "OK   gardes ($Name)"
} else {
    Copy-Item -Recurse -Path (Join-Path $Root 'templates\app') -Destination $project
    # Sans base : DB_NAME, DB_LOGIN et APP_SQL_PASSWORD restent vides.
    $dbName = ''; $login = ''; $password = ''
    if ($hasDb) {
        $dbName = $Database
        $login = Get-EnvValue $dbFile 'DB_LOGIN'
        $password = Get-EnvValue $dbFile 'DB_PASSWORD'
        if ($password -cnotmatch '^[A-Za-z0-9]{12,}$') { throw "Mot de passe illisible dans transverse\databases\$Database.env." }
    }
    $text = (Read-Text (Join-Path $project '.env.example')).
        Replace('__PROJECT__', $Name).
        Replace('__UI_PORT__', "$UiPort").
        Replace('__API_PORT__', "$ApiPort").
        Replace('__DB_NAME__', $dbName).
        Replace('__DB_LOGIN__', $login).
        Replace('__DB_PASSWORD__', $password)
    $text = $text -replace '(?m)^# Modele.*\r?\n', "# Genere par create_app_container.ps1. Ne jamais versionner ce fichier.`n"
    Remove-Item (Join-Path $project '.env.example')

    $domains = Join-Path $project 'gateway\allowed-domains.txt'
    $list = Read-Text $domains
    if ($Git -eq 'github') { $list = $list -replace '(?m)^#(github\.com|api\.github\.com)(\r?)$', '$1$2' }
    if ($Git -eq 'azure') { $list = $list -replace '(?m)^#(dev\.azure\.com)(\r?)$', '$1$2' }
    Write-Lf $domains $list

    foreach ($file in 'vscode\launch.json', 'vscode\tasks.json') {
        $path = Join-Path $project $file
        Write-Lf $path ((Read-Text $path).
            Replace('__API_FOLDER__', $ApiProject).
            Replace('__API_PROJECT__', $ApiProject).
            Replace('__UI_FOLDER__', $UiFolder).
            Replace('__API_PORT__', "$ApiPort").
            Replace('__UI_PORT__', "$UiPort"))
    }
    # .env en dernier : sa presence signifie que les fichiers sont complets.
    Write-Lf $envFile $text
    Remove-Variable text, password, login
    Write-Host "OK   $project"
}

if (-not $hasDb) {
    # Sans base, SQL Server n'est pas branche sur le reseau du projet : il est cree ici, toujours sans Internet.
    Write-Host '3/5 Reseau interne de la boite (sans SQL Server)'
    if (@(docker network ls --format '{{.Name}}') -notcontains "dev-$Name") {
        docker network create --internal "dev-$Name" | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "Creation du reseau dev-$Name impossible." }
    }
    Write-Host "OK   reseau dev-$Name"
} else {
    Write-Host '3/5 Reseau interne entre la boite et SQL Server (SQL coupe quelques secondes)'
    $netFile = Join-Path $sqlDir "networks\$Name.yaml"
    Write-Lf $netFile @"
# Reseau interne du projet $Name, sans Internet. Ajoute par create_app_container.ps1.
services:
  sql:
    networks:
      - p_$Name
networks:
  p_${Name}:
    name: dev-$Name
    internal: true
"@
    $sqlText = Read-Text $sqlEnv
    $files = @((Get-EnvValue $sqlEnv 'COMPOSE_FILE') -split ';' | Where-Object { $_ })
    if ($files -notcontains "networks/$Name.yaml") {
        Write-Lf $sqlEnv (Set-EnvValue $sqlText 'COMPOSE_FILE' (($files + "networks/$Name.yaml") -join ';'))
    }
    try {
        Invoke-Checked $sqlDir { docker compose config --quiet } 'Configuration SQL refusee par Docker.'
    } catch {
        Write-Lf $sqlEnv $sqlText
        throw "$($_.Exception.Message) transverse\.env est remis comme avant."
    }
    Invoke-Checked $sqlDir { docker compose up -d --wait --wait-timeout 300 } 'SQL Server ne redemarre pas. Details : docker compose logs sql   (depuis transverse)'
    Write-Host "OK   reseau dev-$Name"
}

Write-Host '4/5 Boite et passerelle (plusieurs minutes la premiere fois)'
Invoke-Checked $project { docker compose up -d --build } 'La boite ne demarre pas. Corrigez, puis relancez la meme commande.'

Write-Host '5/5 Controle de l isolation'
& "$PSScriptRoot\check.ps1" -Name $Name
if ($LASTEXITCODE -ne 0) { throw "Controle en echec : ne mettez ni code ni jeton dans la boite. Arretez-la : docker compose stop   (depuis $Name)" }

& "$PSScriptRoot\configure_plugins_vscode.ps1" -Name $Name
$ui = Get-EnvValue $envFile 'UI_PORT'
$api = Get-EnvValue $envFile 'API_PORT'
Write-Host ''
Write-Host "Boite prete : $Name   (interface http://localhost:$ui, API http://localhost:$api)"
Write-Host "  VS Code    : Dev Containers: Attach to Running Container > $Name-dev-dev-1   (une fois par poste avant : configure_vscode.ps1)"
Write-Host "  Terminal   : docker compose exec dev bash   (depuis $Name)"
Write-Host '  Clone      : a la main dans la boite, domaine Git ouvert dans gateway\allowed-domains.txt (voir le guide)'
Write-Host "Suite : agents.ps1 -Name $Name -Agents claude   (ou copilot, both)"
