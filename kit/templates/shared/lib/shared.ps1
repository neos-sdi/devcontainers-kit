# Fonctions du dossier des services partages (create_shared.ps1, attach_box.ps1, unseal.ps1).
# A charger apres lib\common.ps1.

# Services actives dans le dossier partage (SERVICES dans .env).
function Get-SharedServices([string]$Dir) {
    return @((Get-EnvValue (Join-Path $Dir '.env') 'SERVICES') -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
}

# Description d'un service : <ServicesDir>\<nom>\service.psd1 (format : README du kit, « Ajouter un service au catalogue »).
function Get-ServiceInfo([string]$ServicesDir, [string]$Name) {
    if ($Name -cnotmatch '^[a-z][a-z0-9-]{0,30}$') { throw "Nom de service refuse : $Name (minuscules, chiffres et tirets)." }
    $file = Join-Path $ServicesDir "$Name\service.psd1"
    if (-not (Test-Path $file)) { throw "Service inconnu : $Name ($file absent)." }
    if (-not (Test-Path (Join-Path $ServicesDir "$Name\compose.yaml"))) { throw "Service $Name : compose.yaml absent." }
    $info = Import-PowerShellDataFile $file
    foreach ($key in 'Label', 'Description') { if (-not $info[$key]) { throw "$file : $key manquant." } }
    if ($info.Label -cnotmatch '^[A-Za-z0-9 ._-]+$') { throw "$file : Label limite aux lettres, chiffres, espaces, points et tirets." }
    $info.Name = $Name
    if (-not $info.Order) { $info.Order = 100 }
    foreach ($key in 'Secrets', 'Requires', 'Notes') { $info[$key] = @($info[$key] | Where-Object { $_ }) }
    foreach ($key in $info.Secrets) { if ($key -cnotmatch '^[A-Z][A-Z0-9_]*$') { throw "$file : nom de secret refuse : $key" } }
    if ($info.Port) {
        if ($info.Port.Key -cnotmatch '^[A-Z][A-Z0-9_]*$' -or [int]$info.Port.From -lt 1024 -or [int]$info.Port.Inner -lt 1) { throw "$file : Port = @{ Key = 'XX_PORT'; From = 1xxxx; Inner = <port du conteneur> }" }
    }
    if ($info.Box) {
        if ([int]$info.Box.Port -lt 1) { throw "$file : Box.Port manquant." }
        if (-not $info.Box.Check) { $info.Box.Check = 'tcp' }
        if ($info.Box.Check -cne 'tcp' -and $info.Box.Check -cnotmatch '^/[A-Za-z0-9/_.?=&-]*$') { throw "$file : Box.Check vaut tcp ou un chemin HTTP (/...)." }
        if (-not $info.Box.Label) { $info.Box.Label = "$($info.Label) joignable" }
        if ($info.Box.Label -cnotmatch '^[A-Za-z0-9 ._-]+$') { throw "$file : Box.Label limite aux lettres, chiffres, espaces, points et tirets." }
    }
    return $info
}

# Tous les services d'un dossier (catalogue du kit, ou services\ du dossier partage), dans l'ordre Order.
function Get-ServiceCatalog([string]$ServicesDir) {
    $dirs = @(Get-ChildItem -Directory -Path $ServicesDir | Where-Object { Test-Path (Join-Path $_.FullName 'service.psd1') })
    return @($dirs | ForEach-Object { Get-ServiceInfo $ServicesDir $_.Name } | Sort-Object { [int]$_.Order }, { $_.Name })
}

# Script facultatif d'un service (init, start, attach, verify). Retourne ce que le script retourne, $null s'il n'existe pas.
function Invoke-ServiceHook([string]$Dir, [string]$Service, [string]$Hook, [hashtable]$Arguments) {
    $script = Join-Path $Dir "services\$Service\$Hook.ps1"
    if (-not (Test-Path $script)) { return $null }
    return (& $script @Arguments)
}

# Apres chaque demarrage : scripts start.ps1 des services (OpenBao : descellement).
function Start-SharedHooks([string]$Dir) {
    foreach ($s in Get-SharedServices $Dir) { Invoke-ServiceHook $Dir $s 'start' @{ Dir = $Dir } | Out-Null }
}

# Identifiant d'une boite, garde dans boxes\<boite>.env : une relance reprend le meme.
function Get-BoxSecret([string]$CredFile, [string]$Key) {
    $value = Get-EnvValue $CredFile $Key
    if (-not $value) {
        $value = New-Secret
        Write-Lf $CredFile (Set-EnvValue (Read-Text $CredFile) $Key "'$value'")
    }
    return $value
}

# Envoie un script a un shell du conteneur par l'entree standard : mots de passe et jetons
# n'apparaissent dans aucune ligne de commande Windows. Retourne la sortie ; code de sortie dans $LASTEXITCODE.
function Invoke-InService([string]$Dir, [string]$Service, [string]$Shell, [string]$Script) {
    $svcName = $Service
    $shellName = $Shell
    Push-Location $Dir
    try {
        # Le # final absorbe le retour chariot que PowerShell ajoute en fin d'entree standard.
        $body = ($Script -replace "`r", '').TrimEnd("`n") + "`n#"
        return (Send-ToCommand $body { $input | docker compose exec -T $svcName $shellName -s })
    } finally {
        Pop-Location
    }
}

# Script sh pour OpenBao, avec le jeton root de .env.
function Invoke-BaoRoot([string]$Dir, [string]$Script, [string]$Failure) {
    $token = Get-EnvValue (Join-Path $Dir '.env') 'BAO_ROOT_TOKEN'
    $out = Invoke-InService $Dir 'openbao' 'sh' "export BAO_TOKEN='$token'`n$Script`n"
    if ($LASTEXITCODE -ne 0) { throw $Failure }
    return $out
}

# Etat d'OpenBao : 'uninitialized', 'sealed' ou 'unsealed'.
function Get-BaoState([string]$Dir) {
    Push-Location $Dir
    try {
        $json = (docker compose exec -T openbao bao status -format=json) -join "`n"
    } finally {
        Pop-Location
    }
    try { $status = $json | ConvertFrom-Json } catch { throw 'OpenBao ne repond pas. Details : docker compose logs openbao' }
    if (-not $status.initialized) { return 'uninitialized' }
    if ($status.sealed) { return 'sealed' }
    return 'unsealed'
}

# Descelle OpenBao avec la cle de .env (scelle a chaque redemarrage du conteneur).
function Unlock-Bao([string]$Dir) {
    $state = Get-BaoState $Dir
    if ($state -eq 'uninitialized') { throw 'OpenBao n est pas initialise : relancez create_shared.ps1.' }
    if ($state -eq 'sealed') {
        $key = Get-EnvValue (Join-Path $Dir '.env') 'BAO_UNSEAL_KEY'
        Invoke-InService $Dir 'openbao' 'sh' "bao operator unseal '$key' >/dev/null`n" | Out-Null
        if ($LASTEXITCODE -ne 0 -or (Get-BaoState $Dir) -ne 'unsealed') { throw 'Descellement d OpenBao impossible.' }
    }
}

# Script psql en superutilisateur (socket locale du conteneur).
function Invoke-PgAdmin([string]$Dir, [string]$Sql, [string]$Failure) {
    $svcSql = $Sql -replace "`r", ''
    Push-Location $Dir
    try {
        $out = Send-ToCommand $svcSql { $input | docker compose exec -T postgres psql -X -q -t -A -v ON_ERROR_STOP=1 -U postgres -d postgres }
        if ($LASTEXITCODE -ne 0) { throw $Failure }
        return $out
    } finally {
        Pop-Location
    }
}

# Script sqlcmd en sa (mot de passe dans l'environnement du conteneur).
function Invoke-SqlAdmin([string]$Dir, [string]$Sql, [string]$Failure) {
    Push-Location $Dir
    try {
        $out = Send-ToCommand $Sql { $input | docker compose exec -T sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -h -1 -W }
        if ($LASTEXITCODE -ne 0) { throw $Failure }
        return @($out | Where-Object { "$_".Trim() } | ForEach-Object { "$_".Trim() })
    } finally {
        Pop-Location
    }
}

# Script kcadm.sh en admin du realm master (mot de passe dans l'environnement du conteneur).
function Invoke-KcAdmin([string]$Dir, [string]$Script, [string]$Failure) {
    $full = @"
k() { /opt/keycloak/bin/kcadm.sh `$* --config /tmp/kcadm.config; }
k config credentials --server http://localhost:8080 --realm master --user admin --password "`$KC_BOOTSTRAP_ADMIN_PASSWORD" >/dev/null || exit 90
$Script
"@
    $out = Invoke-InService $Dir 'keycloak' 'bash' $full
    if ($LASTEXITCODE -ne 0) { throw "$Failure (code $LASTEXITCODE)" }
    return $out
}
