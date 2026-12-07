# Description du service pour create_shared.ps1 et attach_box.ps1 (voir docs/catalogue.md du kit).
@{
    Label       = 'Postgres'
    Description = 'PostgreSQL 17 : une base et un role par boite, avec pgAdmin'
    Order       = 20
    Port        = @{ Key = 'PG_PORT'; From = 15432; Inner = 5432 }
    Secrets     = @('POSTGRES_PASSWORD', 'PGADMIN_PASSWORD')
    Requires    = @()
    Box         = @{ Port = 5432; Check = 'tcp' }
    Windows     = '127.0.0.1:{port}'
    FromBox     = 'postgres:5432'
    Admin       = 'role postgres, POSTGRES_PASSWORD de .env'
    Accounts    = 'base et role Postgres <boite>_app'
    Notes       = @(
        'pgAdmin : `http://localhost:15050` (autre port : PGADMIN_PORT dans `.env`), compte admin@example.com, PGADMIN_PASSWORD de `.env`.'
        'pgAdmin se connecte a Postgres en superutilisateur : son mot de passe donne acces a toutes les bases.'
    )
}
