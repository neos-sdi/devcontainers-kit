# Postgres : les roles des boites n'ouvrent pas les bases systeme.
param([string]$Dir)

Invoke-PgAdmin $Dir 'REVOKE CONNECT ON DATABASE postgres FROM PUBLIC; REVOKE CONNECT ON DATABASE template1 FROM PUBLIC;' 'Initialisation de Postgres en echec.' | Out-Null
Write-Host 'OK   Postgres : bases systeme fermees aux roles des boites'
