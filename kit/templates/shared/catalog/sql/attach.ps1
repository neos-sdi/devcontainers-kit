# SQL Server : base <boite> et login <boite>_app, proprietaire de sa base seulement.
param([string]$Shared, [string]$Name, [string]$CredFile)

$login = "${Name}_app"
$state = Invoke-SqlAdmin $Shared "SET NOCOUNT ON; SELECT CASE WHEN DB_ID(N'$Name') IS NULL THEN 0 ELSE 1 END + CASE WHEN SUSER_ID(N'$login') IS NULL THEN 0 ELSE 1 END;" 'Lecture de l etat SQL impossible.'
if ($state[0] -ne '0' -and -not (Get-EnvValue $CredFile 'SQL_PASSWORD')) { throw "La base SQL $Name ou le compte $login existe deja sans identifiants dans boxes\$Name.env." }
$pw = Get-BoxSecret $CredFile 'SQL_PASSWORD'
$sql = (Read-Text (Join-Path $PSScriptRoot 'create-database.sql')).Replace('__DB__', $Name).Replace('__PASSWORD__', $pw)
Invoke-SqlAdmin $Shared $sql 'Creation de la base SQL en echec. Corrigez, puis relancez.' | Out-Null
Write-Host "OK   SQL Server : base $Name, compte $login"
return @{
    Env  = [ordered]@{ DB_NAME = $Name; DB_LOGIN = $login; APP_SQL_PASSWORD = "'$pw'" }
    Yaml = @(
        'ConnectionStrings__DefaultConnection: "Server=sql,1433;Database=${DB_NAME};User ID=${DB_LOGIN};Password=${APP_SQL_PASSWORD};Encrypt=True;TrustServerCertificate=True"'
        'TEST_SQL_SERVER: "Server=sql,1433;User ID=${DB_LOGIN};Password=${APP_SQL_PASSWORD};Encrypt=True;TrustServerCertificate=True"'
    )
}
