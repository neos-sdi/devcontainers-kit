# Keycloak : realm <boite> et son administrateur <boite>-admin (droits sur ce realm seulement).
param([string]$Shared, [string]$Name, [string]$CredFile)

$pw = Get-BoxSecret $CredFile 'KEYCLOAK_ADMIN_PASSWORD'
$kcAdmin = "$Name-admin"
Invoke-KcAdmin $Shared @"
k get realms/$Name >/dev/null 2>&1 || k create realms -s realm=$Name -s enabled=true >/dev/null || exit 3
k get users -r $Name -q username=$kcAdmin -q exact=true --fields id | grep -q id || k create users -r $Name -s username=$kcAdmin -s enabled=true >/dev/null || exit 4
id=`$(k get users -r $Name -q username=$kcAdmin -q exact=true --fields id --format csv --noquotes | head -n 1)
[ -n "`$id" ] || exit 7
# Profil complet exige par Keycloak, sinon : "Account is not fully set up".
k update users/`$id -r $Name -s firstName=Admin -s lastName=$Name -s email=$kcAdmin@localhost.test -s emailVerified=true -s 'requiredActions=[]' || exit 8
k set-password -r $Name --username $kcAdmin --new-password '$pw' || exit 5
k add-roles -r $Name --uusername $kcAdmin --cclientid realm-management --rolename realm-admin || exit 6
"@ 'Creation du realm Keycloak en echec. Corrigez, puis relancez.' | Out-Null
$issuer = "http://localhost:$(Get-EnvValue (Join-Path $Shared '.env') 'KC_PORT')/realms/$Name"
Write-Host "OK   Keycloak : realm $Name, administrateur du realm $kcAdmin"
Write-Host "     emetteur des jetons $issuer, appele depuis la boite par http://keycloak:8080"
return @{
    Env  = [ordered]@{ KEYCLOAK_REALM = $Name; KEYCLOAK_ISSUER = $issuer; KEYCLOAK_ADMIN_USER = $kcAdmin; KEYCLOAK_ADMIN_PASSWORD = "'$pw'" }
    Yaml = @(
        'KEYCLOAK_URL: http://keycloak:8080'
        'KEYCLOAK_REALM: ${KEYCLOAK_REALM}'
        'KEYCLOAK_ISSUER: ${KEYCLOAK_ISSUER}'
        'KEYCLOAK_ADMIN_USER: ${KEYCLOAK_ADMIN_USER}'
        'KEYCLOAK_ADMIN_PASSWORD: ${KEYCLOAK_ADMIN_PASSWORD}'
    )
}
