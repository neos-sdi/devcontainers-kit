# Description du service pour create_shared.ps1 et attach_box.ps1 (voir README du kit : « Ajouter un service au catalogue »).
@{
    Label       = 'Keycloak'
    Description = 'Keycloak 26 (mode developpement) : un realm par boite'
    Order       = 30
    Port        = @{ Key = 'KC_PORT'; From = 18080; Inner = 8080 }
    Secrets     = @('KC_ADMIN_PASSWORD')
    Requires    = @()
    Box         = @{ Port = 8080; Check = '/realms/master' }
    Windows     = 'http://localhost:{port}'
    FromBox     = 'http://keycloak:8080'
    Admin       = 'admin, KC_ADMIN_PASSWORD de .env'
    Accounts    = 'realm Keycloak <boite>'
    Notes       = @(
        'Keycloak tourne en mode developpement (`start-dev`, base H2) : pas pour de la production.'
        'Emetteur des jetons Keycloak : `http://localhost:<port>/realms/<boite>` (le navigateur Windows). Dans la boite, l''API lit les metadonnees par `http://keycloak:8080` : validez l''emetteur avec KEYCLOAK_ISSUER.'
    )
}
