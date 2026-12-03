# Description du service pour create_shared.ps1 et attach_box.ps1 (voir README du kit : « Ajouter un service au catalogue »).
@{
    Label       = 'Postgres'
    Description = 'PostgreSQL 17 : une base et un role par boite'
    Order       = 20
    Port        = @{ Key = 'PG_PORT'; From = 15432; Inner = 5432 }
    Secrets     = @('POSTGRES_PASSWORD')
    Requires    = @()
    Box         = @{ Port = 5432; Check = 'tcp' }
    Windows     = '127.0.0.1:{port}'
    FromBox     = 'postgres:5432'
    Admin       = 'role postgres, POSTGRES_PASSWORD de .env'
    Accounts    = 'base et role Postgres <boite>_app'
    Notes       = @()
}
