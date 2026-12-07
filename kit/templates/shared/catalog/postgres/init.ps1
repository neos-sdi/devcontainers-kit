# Postgres : les roles des boites n'ouvrent pas les bases systeme.
param([string]$Dir)

Invoke-PgAdmin $Dir 'REVOKE CONNECT ON DATABASE postgres FROM PUBLIC; REVOKE CONNECT ON DATABASE template1 FROM PUBLIC;' 'Initialisation de Postgres en echec.' | Out-Null
Write-Host 'OK   Postgres : bases systeme fermees aux roles des boites'

# pgAdmin : mot de passe du role postgres dans le stockage de son utilisateur, pour une connexion sans saisie.
# Absent d'un dossier cree avant son ajout : son compose.yaml n'est pas remplace.
Push-Location $Dir
try { $services = @(docker compose config --services) } finally { Pop-Location }
if ($services -contains 'pgadmin') {
    $pw = Get-EnvValue (Join-Path $Dir '.env') 'POSTGRES_PASSWORD'
    # Envoye par l'entree standard : le mot de passe n'apparait dans aucune ligne de commande.
    Invoke-InService $Dir 'pgadmin' 'sh' @"
umask 077
store=/var/lib/pgadmin/storage/admin_example.com
mkdir -p "`$store" && printf '%s\n' 'postgres:5432:*:postgres:$pw' > "`$store/pgpass" && chmod 600 "`$store/pgpass"
"@ | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Initialisation de pgAdmin en echec.' }
    Write-Host 'OK   pgAdmin : connexion au Postgres partage prete'
}
