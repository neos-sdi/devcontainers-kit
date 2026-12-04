# Controle les frontieres d'une boite demarree. Code de sortie 0 si tout est bon.
# A lancer depuis le dossier de la boite ; -Name est facultatif.
param([string]$Name = '')
. "$PSScriptRoot\lib\common.ps1"
$Name = Resolve-ProjectName $Name

$project = Get-ProjectPath $Name
$envFile = Join-Path $project '.env'
$db = Get-EnvValue $envFile 'DB_NAME'
$login = Get-EnvValue $envFile 'DB_LOGIN'
Assert-Docker
$script:failures = 0

function Test-Point([string]$Label, [bool]$Ok) {
    if ($Ok) { Write-Host "OK   $Label" } else { Write-Host "KO   $Label" -ForegroundColor Red; $script:failures++ }
}

# Vu depuis Windows
$container = "$Name-dev-dev-1"
$mounts = @(docker inspect $container --format '{{range .Mounts}}{{.Type}} {{end}}')
Test-Point 'aucun dossier Windows partage' ($LASTEXITCODE -eq 0 -and (($mounts -join ' ') -notmatch 'bind'))
$privileged = docker inspect $container --format '{{.HostConfig.Privileged}} {{.HostConfig.CapDrop}} {{.HostConfig.SecurityOpt}}'
Test-Point 'conteneur sans privilege' ($privileged -match '^false \[ALL\] \[no-new-privileges')
$networks = @(docker inspect $container --format '{{range $k, $v := .NetworkSettings.Networks}}{{$k}} {{end}}')
Test-Point 'boite sur le seul reseau du projet' ((($networks -join ' ').Trim()) -eq "dev-$Name")
$internal = docker network inspect "dev-$Name" --format '{{.Internal}}'
Test-Point 'reseau du projet sans Internet' ($internal -eq 'true')
$ports = @(docker port "$Name-dev-gateway-1")
Test-Point 'ports ouverts sur 127.0.0.1 seulement' ($ports.Count -gt 0 -and -not ($ports | Where-Object { $_ -notmatch '-> 127\.0\.0\.1:' }))
$proxy = "$(docker ps --filter "name=^$ProxyContainer$" --format '{{.Ports}}')"
if ($proxy) { Test-Point 'proxy par nom sur 127.0.0.1 seulement' ($proxy -notmatch '(^|[ ,])(0\.0\.0\.0|\[::\]|:::)') }
# La passerelle a une route vers l'exterieur : elle ne doit pas joindre l'API Docker de Docker Desktop.
docker exec "$Name-dev-gateway-1" sh -c 'socat -T 3 /dev/null TCP:192.168.65.7:2375,connect-timeout=3 >/dev/null 2>&1'
Test-Point 'API Docker injoignable depuis la passerelle' ($LASTEXITCODE -ne 0)

# Docker Desktop : CVE-2025-9074 (API Docker joignable depuis un conteneur) corrigee en 4.44.3.
$platform = "$(docker version --format '{{.Server.Platform.Name}}')"
if ($platform -match 'Docker Desktop (\d+\.\d+\.\d+)') {
    Test-Point "Docker Desktop a jour ($($Matches[1]), 4.44.3 minimum)" ([version]$Matches[1] -ge [version]'4.44.3')
} else {
    Write-Host "ATTENTION version de Docker Desktop illisible ($platform) : verifiez qu elle est 4.44.3 ou plus" -ForegroundColor Yellow
}
# Reglage Docker Desktop "Expose daemon on tcp://localhost:2375 without TLS" : doit etre desactive.
$client = New-Object Net.Sockets.TcpClient
try {
    $exposed = $false
    try { $exposed = $client.ConnectAsync('127.0.0.1', 2375).Wait(1000) } catch { $exposed = $false }
    Test-Point 'API Docker non exposee sur localhost:2375' (-not $exposed)
} finally {
    $client.Dispose()
}

# Droits du compte SQL (boite sans base : rien a controler)
if ($db) {
    $query = @"
SET NOCOUNT ON;
EXECUTE AS LOGIN = N'$login';
IF IS_SRVROLEMEMBER('sysadmin') = 1 OR IS_SRVROLEMEMBER('dbcreator') = 1 THROW 50001, 'droits excessifs', 1;
IF HAS_PERMS_BY_NAME(NULL, NULL, 'CREATE ANY DATABASE') <> 1 THROW 50002, 'droit de test absent', 1;
IF EXISTS (SELECT 1 FROM sys.databases WHERE database_id > 4 AND name <> N'$db' AND HAS_DBACCESS(name) = 1
           AND owner_sid <> SUSER_SID(N'$login')) THROW 50003, 'acces a une autre base', 1;
REVERT;
GO
"@
    # SQL Server des services partages (attach_box.ps1).
    $sqlDir = Get-EnvValue $envFile 'SHARED_DIR'
    if (-not $sqlDir -or -not (Test-Path (Join-Path $sqlDir '.env'))) {
        Test-Point "compte SQL limite a sa base (SQL Server introuvable : $sqlDir)" $false
    } else {
        Push-Location $sqlDir
        try {
            Send-ToCommand $query { $input | docker compose exec -T sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b } | Out-Null
            Test-Point 'compte SQL limite a sa base' ($LASTEXITCODE -eq 0)
        } finally {
            Pop-Location
        }
    }
} else {
    Write-Host 'OK   boite sans base SQL'
}

# Vu depuis la boite
# Services partages relies (attach_box.ps1) : joignables ; les autres : injoignables.
$sharedServices = Get-EnvValue $envFile 'SHARED_SERVICES'
if ($sharedServices -cnotmatch '^[a-z0-9,-]*$') { throw 'SHARED_SERVICES illisible dans .env.' }
$linked = @($sharedServices -split ',' | Where-Object { $_ })
$probes = @()
$sharedDir = Get-EnvValue $envFile 'SHARED_DIR'
if ($sharedDir -and (Test-Path (Join-Path $sharedDir 'services'))) {
    foreach ($folder in Get-ChildItem -Directory -Path (Join-Path $sharedDir 'services')) {
        $file = Join-Path $folder.FullName 'service.psd1'
        if (-not (Test-Path $file)) { continue }
        $info = Import-PowerShellDataFile $file
        if (-not $info.Box) { continue }
        $svc = $folder.Name
        $port = [int]$info.Box.Port
        $check = if ($info.Box.Check) { $info.Box.Check } else { 'tcp' }
        $label = if ($info.Box.Label) { $info.Box.Label } else { "$($info.Label) joignable" }
        if ($svc -cnotmatch '^[a-z][a-z0-9-]*$' -or $port -lt 1 -or $label -cnotmatch '^[A-Za-z0-9 ._-]+$' -or "$($info.Label)" -cnotmatch '^[A-Za-z0-9 ._-]+$' -or
            ($check -cne 'tcp' -and $check -cnotmatch '^/[A-Za-z0-9/_.?=&-]*$')) { throw "$file illisible." }
        if ($linked -notcontains $svc) {
            $probes += "! timeout 5 bash -c '</dev/tcp/$svc/$port' 2>/dev/null; point `"$($info.Label) injoignable`" `$?"
        } elseif ($check -eq 'tcp') {
            $probes += "timeout 5 bash -c '</dev/tcp/$svc/$port' 2>/dev/null; point `"$label`" `$?"
        } else {
            $probes += "[ `"`$(code '%{http_code}' 'http://${svc}:$port$check')`" = 200 ]; point `"$label`" `$?"
        }
    }
}
$inBox = ((Read-Text (Join-Path $PSScriptRoot 'lib\check.sh')) -replace "`r", '').Replace('__SHARED_PROBES__', ($probes -join "`n"))
Push-Location $project
try {
    Send-ToCommand $inBox { $input | docker compose exec -T dev bash -s }
    if ($LASTEXITCODE -ne 0) { $script:failures++ }
} finally {
    Pop-Location
}

# Boite dans un depot Git : son .env ne doit etre ni suivi ni pouvoir l'etre.
$gitRoot = Get-GitRoot $Root
if ($gitRoot) {
    $exposed = @(Get-GitExposedFiles $gitRoot (Get-SecretFiles $Root))
    Test-Point "secrets ignores par le depot Git $gitRoot" ($exposed.Count -eq 0)
    foreach ($e in $exposed) { Write-Host "       non ignore ou deja suivi : $e" -ForegroundColor Red }
}

# VS Code sur Windows : avertissement seulement, la boite elle-meme n'en depend pas.
$vsFile = Join-Path (Get-VsCodeUserDir) 'settings.json'
if (Test-Path $vsFile) {
    $vsIssues = @(Get-VsCodeSettingsIssues ([IO.File]::ReadAllText($vsFile)))
    if ($vsIssues.Count) { Write-Host "ATTENTION VS Code peut preter vos identifiants a la boite ($($vsIssues.Count) reglage(s)) : lancez configure_vscode.ps1" -ForegroundColor Yellow }
    else { Write-Host 'OK   VS Code regle pour ne pas preter vos identifiants (hors comptage)' }
} else {
    Write-Host 'ATTENTION VS Code non regle (settings.json absent) : lancez configure_vscode.ps1 avant de vous connecter' -ForegroundColor Yellow
}

if ($script:failures -eq 0) { Write-Host 'Isolation conforme.'; exit 0 }
Write-Host 'Isolation NON conforme.' -ForegroundColor Red
exit 1
