# Description du service pour create_shared.ps1 et attach_box.ps1 (voir README du kit : « Ajouter un service au catalogue »).
@{
    Label       = 'SQL Server'
    Description = 'SQL Server 2022 Developer : une base et un compte par boite'
    Order       = 10
    Port        = @{ Key = 'SQL_PORT'; From = 14333; Inner = 1433 }
    Secrets     = @('MSSQL_SA_PASSWORD')
    Requires    = @()
    Box         = @{ Port = 1433; Check = 'tcp' }
    Windows     = '127.0.0.1,{port} (SSMS)'
    FromBox     = 'sql,1433'
    Admin       = 'compte sa, MSSQL_SA_PASSWORD de .env'
    Accounts    = 'base et login SQL <boite>_app'
    Notes       = @()
}
