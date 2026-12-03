# Par le reseau (mot de passe exige) : le role de la boite ouvre sa base, pas la base postgres.
param([string]$Shared, [string]$Name, [string]$CredFile)

$login = "${Name}_app"
$pw = Get-EnvValue $CredFile 'PG_PASSWORD'
Invoke-InService $Shared 'postgres' 'bash' "export PGPASSWORD='$pw'; psql -X -h postgres -U $login -d $Name -tAc 'SELECT 1' >/dev/null 2>&1 || exit 3; ! psql -X -h postgres -U $login -d postgres -tAc 'SELECT 1' >/dev/null 2>&1 || exit 4`n" | Out-Null
if ($LASTEXITCODE -ne 0) { throw "Postgres : controle du role $login (code $LASTEXITCODE)" }
return "Postgres : $login n ouvre que sa base"
