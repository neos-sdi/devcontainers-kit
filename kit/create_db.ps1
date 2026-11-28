# Cree une base sur le SQL Server transverse, avec son propre compte limite a cette base.
# A lancer avant create_app_container.ps1. Peut etre relance : rien n'est recree ni change.
param(
    # Nom de la base, du compte (<nom>_app) et, ensuite, du projet.
    [Parameter(Mandatory = $true)][string]$Name
)
. "$PSScriptRoot\lib\common.ps1"

Assert-ProjectName $Name
$login = "${Name}_app"
$sqlDir = Join-Path $Root 'transverse'
$envFile = Join-Path $sqlDir '.env'
$dbDir = Join-Path $sqlDir 'databases'
$dbFile = Join-Path $dbDir "$Name.env"
if (-not (Test-Path $envFile)) { throw 'transverse\.env absent : lancez d abord init.ps1.' }

# Envoie un script a sqlcmd en sa (le mot de passe sa vient de .env, dans le conteneur).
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

Write-Host '1/4 SQL Server'
Assert-Docker
Invoke-Checked $sqlDir { docker compose up -d --wait --wait-timeout 300 } 'SQL Server ne demarre pas. Details : docker compose logs sql   (depuis transverse)'
Write-Host 'OK   demarre'

Write-Host '2/4 Base et compte'
$state = Invoke-SqlAdmin "SET NOCOUNT ON; SELECT CASE WHEN DB_ID(N'$Name') IS NULL THEN 0 ELSE 1 END, CASE WHEN SUSER_ID(N'$login') IS NULL THEN 0 ELSE 1 END;" 'Lecture de l etat SQL impossible.'
$parts = @($state[0] -split '\s+')
$dbExists = $parts[0] -eq '1'
$loginExists = $parts[1] -eq '1'
$resume = Test-Path $dbFile
if (-not $resume -and ($dbExists -or $loginExists)) {
    throw "La base $Name ou le compte $login existe deja, sans fichier transverse\databases\$Name.env : choisissez un autre nom."
}
if ($resume) {
    $password = Get-EnvValue $dbFile 'DB_PASSWORD'
    Write-Host "Reprise : transverse\databases\$Name.env existe, son mot de passe est garde."
} else {
    $password = New-Secret
    New-Item -ItemType Directory -Force -Path $dbDir | Out-Null
    # Ecrit avant la creation : en cas d'echec, la relance reprend le meme mot de passe.
    Write-Lf $dbFile @"
# Genere par create_db.ps1. Lu par create_app_container.ps1. Ne jamais versionner ce fichier.
DB_NAME=$Name
DB_LOGIN=$login
DB_PASSWORD='$password'
"@
}
if ($password -cnotmatch '^[A-Za-z0-9]{12,}$') { throw "Mot de passe illisible dans transverse\databases\$Name.env." }
$sql = (Read-Text (Join-Path $sqlDir 'sql\create-database.sql')).Replace('__DB__', $Name).Replace('__PASSWORD__', $password)
Invoke-SqlAdmin $sql 'La creation de la base a echoue. Corrigez, puis relancez la meme commande.' | Out-Null
Remove-Variable sql
Write-Host "OK   base $Name, compte $login (mot de passe dans transverse\databases\$Name.env, jamais affiche)"

Write-Host '3/4 Connexion avec le compte de la base'
# Mot de passe (1re ligne) puis requete passent par l'entree standard : rien dans les lignes de commande.
$check = "SET NOCOUNT ON; SELECT DB_NAME(), IS_MEMBER('db_owner'), IS_SRVROLEMEMBER('sysadmin'), (SELECT COUNT(*) FROM sys.databases WHERE name <> DB_NAME() AND database_id > 4 AND HAS_DBACCESS(name) = 1);"
$probe = "read -r p; SQLCMDPASSWORD=`$p exec /opt/mssql-tools18/bin/sqlcmd -S localhost -U $login -d $Name -C -b -h -1 -W"
Push-Location $sqlDir
try {
    $out = Send-ToCommand "$password`n$check`nGO`n" { $input | docker compose exec -T sql bash -c $probe }
    if ($LASTEXITCODE -ne 0) { throw "Le compte $login ne peut pas se connecter a sa base." }
} finally {
    Pop-Location
}
Remove-Variable password
$row = @("$(@($out | Where-Object { "$_".Trim() })[0])".Trim() -split '\s+')
if ($row[0] -ne $Name) { throw "Le compte $login n arrive pas sur la base $Name." }
if ($row[1] -ne '1') { throw "Le compte $login n est pas proprietaire de sa base." }
if ($row[2] -ne '0') { throw "Le compte $login est administrateur du serveur : supprimez-le." }
Write-Host "OK   $login se connecte a $Name, proprietaire de cette base, pas administrateur"

Write-Host '4/4 Cloisonnement'
if ($row[3] -ne '0') { throw "Le compte $login peut ouvrir $($row[3]) autre(s) base(s) de projet." }
Write-Host 'OK   aucune autre base de projet accessible'

Write-Host ''
Write-Host "Base prete : $Name"
Write-Host "Suite : create_app_container.ps1 -Name $Name"
