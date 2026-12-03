# Description du service pour create_shared.ps1 et attach_box.ps1 (voir README du kit : « Ajouter un service au catalogue »).
@{
    Label       = 'SonarQube'
    Description = 'SonarQube Community Build (analyse de code) : un projet et un jeton par boite'
    Order       = 50
    Port        = @{ Key = 'SONAR_PORT'; From = 19000; Inner = 9000 }
    Secrets     = @('SONAR_DB_PASSWORD')
    Requires    = @('postgres')
    Box         = @{ Port = 9000; Check = '/api/system/status' }
    Windows     = 'http://localhost:{port}'
    FromBox     = 'http://sonarqube:9000'
    Admin       = 'admin, SONAR_ADMIN_PASSWORD de .env'
    Accounts    = 'projet SonarQube <boite> et son jeton d''analyse'
    Notes       = @(
        'SonarQube demande environ 3 Go de memoire et met une a deux minutes a demarrer. Sa base est dans Postgres (base `sonarqube_srv`).'
        'Le jeton d''une boite ne sert qu''a analyser son projet : il ne peut ni administrer SonarQube, ni lire les autres projets.'
    )
}
