# Supprime un projet : sa boite (conteneurs, volumes, images, reseaux, dossier) et sa base SQL.
# Irreversible : le code non pousse et les donnees de la base sont perdus. Demande de retaper le nom.
param(
    [Parameter(Mandatory = $true)][string]$Name,
    # Garde la base, son compte et transverse\databases\<base>.env (pour une nouvelle boite plus tard).
    [switch]$KeepDatabase
)
. "$PSScriptRoot\lib\common.ps1"

Assert-ProjectName $Name
$project = Join-Path $Root $Name
$envFile = Join-Path $project '.env'
$sqlDir = Join-Path $Root 'transverse'
$sqlEnv = Join-Path $sqlDir '.env'
$netFile = Join-Path $sqlDir "networks\$Name.yaml"
if (-not (Test-Path $sqlEnv)) { throw 'transverse\.env absent : rien a supprimer avec ce kit.' }
Assert-Docker

function Invoke-SqlAdmin([string]$Sql, [string]$Failure) {
    Push-Location $sqlDir
    try {
        $out = Send-ToCommand $Sql { $input | docker compose exec -T sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -h -1 -W }
        if ($LASTEXITCODE -ne 0) { throw $Failure }
        return @($out | Where-Object { "$_".Trim() } | ForEach-Object { "$_".Trim() })
    } finally {
        Pop-Location
    }
}

Write-Host '1/5 Inventaire'
$hasBox = Test-Path $envFile
if ((Test-Path $project) -and -not $hasBox) { throw "Le dossier $Name n a pas de .env : il n a pas ete cree par create_app_container.ps1, rien n est supprime." }
$db = $Name
if ($hasBox) { $db = Get-EnvValue $envFile 'DB_NAME' }
# DB_NAME vide : boite creee sans base, aucune base a supprimer.
$withDb = $false
$dbFile = ''
$login = ''
if ($db) {
    Assert-ProjectName $db
    $dbFile = Join-Path $sqlDir "databases\$db.env"
    $login = "${db}_app"
    foreach ($other in @(Get-ChildItem (Join-Path $Root '*\.env') -ErrorAction SilentlyContinue)) {
        $owner = Split-Path -Leaf $other.DirectoryName
        if ($owner -cne $Name -and (Get-EnvValue $other.FullName 'DB_NAME') -ceq $db) { $KeepDatabase = $true; Write-Host "La base $db sert aussi a $owner : elle est gardee." }
    }
    $withDb = (-not $KeepDatabase) -and (Test-Path $dbFile)
}

$volumes = @(docker volume ls --format '{{.Name}}' | Where-Object { @("$Name-code", "$Name-home") -contains $_ })
$networks = @(docker network ls --format '{{.Name}}' | Where-Object { @("$Name-outside", "dev-$Name") -contains $_ })
$containers = @(docker ps -a --filter "label=com.docker.compose.project=$Name-dev" --format '{{.Names}}')
$images = @(docker images --format '{{.Repository}}:{{.Tag}}' | Where-Object { @("$Name-dev:local", "$Name-gateway:local") -contains $_ })
if (-not $hasBox -and -not $withDb -and -not (Test-Path $netFile) -and ($volumes.Count + $networks.Count + $containers.Count) -eq 0) {
    throw "Rien a supprimer pour $Name."
}

$dbObjects = @()
if ($withDb) {
    Invoke-Checked $sqlDir { docker compose up -d --wait --wait-timeout 300 } 'SQL Server ne demarre pas.'
    # Bases de tests creees par le compte, en plus de la base du projet.
    $dbObjects = Invoke-SqlAdmin "SET NOCOUNT ON; SELECT name FROM sys.databases WHERE name = N'$db' OR (database_id > 4 AND owner_sid = SUSER_SID(N'$login'));" 'Lecture des bases impossible.'
}

# Code non pousse dans la boite : signale avant confirmation.
$unsaved = @()
if ($containers -contains "$Name-dev-dev-1" -and @(docker ps --format '{{.Names}}') -contains "$Name-dev-dev-1") {
    # Le script passe par l'entree standard : ses guillemets ne sont pas abimes par PowerShell 5.1.
    # Le # final absorbe le retour chariot que PowerShell ajoute en fin de ligne.
    $probe = 'for g in $(find /workspace -maxdepth 3 -name .git -type d 2>/dev/null); do r=$(dirname "$g"); c=$(git -C "$r" status --porcelain 2>/dev/null | wc -l); u=$(git -C "$r" rev-list --count --branches --not --remotes 2>/dev/null || echo "?"); if [ "$c" != 0 ] || [ "$u" != 0 ]; then echo "$r : $c fichier(s) modifie(s), $u commit(s) non pousse(s)"; fi; done #'
    $unsaved = @(Send-ToCommand $probe { $input | docker exec -i "$Name-dev-dev-1" bash -s } 2>$null)
}

Write-Host ''
Write-Host "Seront supprimes DEFINITIVEMENT pour $Name :" -ForegroundColor Yellow
if ($containers.Count) { Write-Host "  Conteneurs : $($containers -join ', ')" }
if ($volumes.Count) { Write-Host "  Volumes    : $($volumes -join ', ')   (code et connexions des agents)" }
if ($networks.Count) { Write-Host "  Reseaux    : $($networks -join ', ')" }
if ($images.Count) { Write-Host "  Images     : $($images -join ', ')" }
if (Test-Path $project) { Write-Host "  Dossier    : $project" }
if (Test-Path $netFile) { Write-Host "  Reseau SQL : transverse\networks\$Name.yaml (SQL coupe quelques secondes)" }
if ($withDb) { Write-Host "  SQL        : base(s) $($dbObjects -join ', '), compte $login, transverse\databases\$db.env" }
elseif ($dbFile -and (Test-Path $dbFile)) { Write-Host "  Base $db gardee." }
foreach ($line in $unsaved) { Write-Host "  ATTENTION  $line" -ForegroundColor Red }
Write-Host ''
$answer = Read-Host "Pour confirmer, tapez le nom du projet ($Name)"
if ("$answer".Trim() -cne $Name) { throw 'Confirmation differente du nom : rien n a ete supprime.' }

Write-Host '2/5 Boite'
if ($hasBox) {
    Invoke-Checked $project { docker compose down --volumes --rmi local --remove-orphans } 'Arret de la boite impossible. Relancez la meme commande.'
}
# Restes eventuels (dossier deja efface a la main, creation interrompue).
foreach ($c in @(docker ps -aq --filter "label=com.docker.compose.project=$Name-dev")) { docker rm -f $c | Out-Null }
foreach ($v in @(docker volume ls --format '{{.Name}}' | Where-Object { @("$Name-code", "$Name-home") -contains $_ })) { docker volume rm $v | Out-Null }
foreach ($i in @(docker images --format '{{.Repository}}:{{.Tag}}' | Where-Object { @("$Name-dev:local", "$Name-gateway:local") -contains $_ })) { docker image rm $i | Out-Null }
Write-Host 'OK   conteneurs, volumes et images'

Write-Host '3/5 Reseau entre la boite et SQL Server'
$sqlText = Read-Text $sqlEnv
$files = @((Get-EnvValue $sqlEnv 'COMPOSE_FILE') -split ';' | Where-Object { $_ -and $_ -ne "networks/$Name.yaml" })
Write-Lf $sqlEnv (Set-EnvValue $sqlText 'COMPOSE_FILE' ($files -join ';'))
if (Test-Path $netFile) { Remove-Item $netFile }
Invoke-Checked $sqlDir { docker compose up -d --wait --wait-timeout 300 } 'SQL Server ne redemarre pas. Details : docker compose logs sql   (depuis transverse)'
foreach ($n in @(docker network ls --format '{{.Name}}' | Where-Object { @("$Name-outside", "dev-$Name") -contains $_ })) {
    docker network rm $n | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "Le reseau $n est encore utilise." }
}
Write-Host 'OK   reseaux'

Write-Host '4/5 Base SQL'
if ($withDb) {
    $drop = "SET NOCOUNT ON;`n"
    foreach ($base in $dbObjects) {
        if ($base -cnotmatch '^[A-Za-z0-9_-]+$') { throw "Nom de base inattendu : $base. Rien n a ete supprime dans SQL." }
        $drop += "ALTER DATABASE [$base] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE [$base];`n"
    }
    $drop += "IF SUSER_ID(N'$login') IS NOT NULL DROP LOGIN [$login];`nGO`n"
    Invoke-SqlAdmin $drop 'Suppression SQL en echec. Relancez la meme commande.' | Out-Null
    Remove-Item $dbFile
    Write-Host "OK   $($dbObjects -join ', ') et $login supprimes"
} else {
    Write-Host 'OK   rien a faire'
}

Write-Host '5/5 Dossier et verification'
if (Test-Path $project) { Remove-Item -Recurse -Force $project }
$left = @(docker ps -a --filter "label=com.docker.compose.project=$Name-dev" --format '{{.Names}}') +
    @(docker volume ls --format '{{.Name}}' | Where-Object { @("$Name-code", "$Name-home") -contains $_ }) +
    @(docker network ls --format '{{.Name}}' | Where-Object { @("$Name-outside", "dev-$Name") -contains $_ })
if (Test-Path $project) { $left += $project }
if ($withDb) {
    $still = Invoke-SqlAdmin "SET NOCOUNT ON; SELECT name FROM sys.databases WHERE name = N'$db' UNION ALL SELECT name FROM sys.server_principals WHERE name = N'$login';" 'Verification SQL impossible.'
    $left += $still
}
if ($left.Count) { throw "Restes : $($left -join ', ')" }
Write-Host "OK   plus rien pour $Name"
Write-Host ''
Write-Host "Projet $Name supprime."
