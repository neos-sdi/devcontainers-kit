# Description du service pour create_shared.ps1 et attach_box.ps1 (voir README du kit : « Ajouter un service au catalogue »).
@{
    Label       = 'OpenBao'
    Description = 'OpenBao 2.7 (coffre de secrets) : une policy et un jeton par boite'
    Order       = 40
    Port        = @{ Key = 'BAO_PORT'; From = 18200; Inner = 8200 }
    Secrets     = @()
    Requires    = @()
    Box         = @{ Port = 8200; Check = '/v1/sys/health'; Label = 'OpenBao joignable et descelle' }
    Windows     = 'http://localhost:{port}'
    FromBox     = 'http://openbao:8200'
    Admin       = 'jeton BAO_ROOT_TOKEN de .env'
    Accounts    = 'policy box-<boite> et jeton OpenBao'
    Notes       = @(
        'OpenBao est scelle a chaque redemarrage de son conteneur : lancez `unseal.ps1`. La cle de descellement est dans `.env` (environnement de developpement seulement).'
    )
}
