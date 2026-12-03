# Postgres : base <boite> et role <boite>_app, proprietaire de sa base seulement.
param([string]$Shared, [string]$Name, [string]$CredFile)

$login = "${Name}_app"
$exists = Invoke-PgAdmin $Shared "SELECT count(*) FROM pg_roles WHERE rolname = '$login';" 'Lecture de l etat Postgres impossible.'
if ("$(@($exists)[0])".Trim() -ne '0' -and -not (Get-EnvValue $CredFile 'PG_PASSWORD')) { throw "Le role Postgres $login existe deja sans identifiants dans boxes\$Name.env." }
$pw = Get-BoxSecret $CredFile 'PG_PASSWORD'
Invoke-PgAdmin $Shared @"
SELECT format('CREATE ROLE %I LOGIN', '$login') WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = '$login')\gexec
ALTER ROLE "$login" WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE PASSWORD '$pw';
SELECT format('CREATE DATABASE %I OWNER %I', '$Name', '$login') WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '$Name')\gexec
REVOKE ALL ON DATABASE "$Name" FROM PUBLIC;
REVOKE CONNECT ON DATABASE postgres FROM PUBLIC;
REVOKE CONNECT ON DATABASE template1 FROM PUBLIC;
"@ 'Creation de la base Postgres en echec. Corrigez, puis relancez.' | Out-Null
Write-Host "OK   Postgres : base $Name, role $login"
return @{
    Env  = [ordered]@{ PG_DATABASE = $Name; PG_USER = $login; PG_PASSWORD = "'$pw'" }
    Yaml = @('ConnectionStrings__Postgres: "Host=postgres;Port=5432;Database=${PG_DATABASE};Username=${PG_USER};Password=${PG_PASSWORD}"')
}
