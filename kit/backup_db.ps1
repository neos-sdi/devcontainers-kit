# Sauvegarde une base du SQL Server transverse dans un fichier .bak sur Windows (dev-infra\backups par defaut).
# Sauvegarde complete "copy-only" : elle ne perturbe aucune autre sauvegarde. Le fichier est verifie avant copie.
param(
    [Parameter(Mandatory = $true)][string]$Name,
    # Dossier Windows de destination. Hors de tout depot Git : une sauvegarde contient toutes les donnees.
    [string]$Destination = ''
)
. "$PSScriptRoot\lib\common.ps1"

Assert-ProjectName $Name
$sqlDir = Join-Path $Root 'transverse'
if (-not (Test-Path (Join-Path $sqlDir '.env'))) { throw 'transverse\.env absent : lancez d abord init.ps1.' }
if (-not $Destination) { $Destination = Join-Path $Root 'backups' }
$Destination = [IO.Path]::GetFullPath($Destination)
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$file = "$Name-$stamp.bak"
# Dans un depot Git, la sauvegarde doit y etre ignoree (cas de dev-infra versionne avec son .gitignore).
$gitRoot = Get-GitRoot $Destination
if (@(Get-GitExposedFiles $gitRoot @(Join-Path $Destination $file)).Count) {
    throw "$gitRoot est un depot Git qui n ignore pas $file : une sauvegarde ne doit pas y entrer."
}
$inside = "/var/opt/mssql/backup/$file"

function Invoke-SqlAdmin([string]$Sql, [string]$Failure) {
    Push-Location $sqlDir
    try {
        $out = Send-ToCommand $Sql { $input | docker compose exec -T sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -h -1 -W }
        if ($LASTEXITCODE -ne 0) { throw $Failure }
        return @($out | Where-Object { "$_".Trim() } | ForEach-Object { "$_".Trim() })
    } finally {
        Pop-Location
    }
}

Write-Host '1/4 SQL Server'
Assert-Docker
Invoke-Checked $sqlDir { docker compose up -d --wait --wait-timeout 300 } 'SQL Server ne demarre pas. Details : docker compose logs sql   (depuis transverse)'
$exists = Invoke-SqlAdmin "SET NOCOUNT ON; SELECT CASE WHEN DB_ID(N'$Name') IS NULL THEN 0 ELSE 1 END;" 'Lecture de l etat SQL impossible.'
if ($exists[0] -ne '1') { throw "Base inconnue sur le SQL Server transverse : $Name" }
Write-Host 'OK   base trouvee'

Write-Host '2/4 Sauvegarde dans le conteneur SQL'
Invoke-Checked $sqlDir { docker compose exec -T sql mkdir -p /var/opt/mssql/backup } 'Dossier de sauvegarde impossible a creer dans le conteneur.'
Invoke-SqlAdmin "BACKUP DATABASE [$Name] TO DISK = N'$inside' WITH COPY_ONLY, INIT, CHECKSUM, COMPRESSION, STATS = 50;`nGO`n" 'La sauvegarde a echoue.' | Out-Null
Write-Host 'OK   sauvegarde faite'

Write-Host '3/4 Verification du fichier'
Invoke-SqlAdmin "RESTORE VERIFYONLY FROM DISK = N'$inside' WITH CHECKSUM;`nGO`n" 'Le fichier de sauvegarde est illisible : il n est pas copie.' | Out-Null
Write-Host 'OK   fichier lisible, sommes de controle bonnes'

Write-Host '4/4 Copie sur Windows'
New-Item -ItemType Directory -Force -Path $Destination | Out-Null
$target = Join-Path $Destination $file
try {
    Invoke-Checked $sqlDir { docker compose cp "sql:$inside" $target } 'Copie vers Windows impossible.'
} finally {
    # Le fichier ne reste pas dans le conteneur : il prendrait de la place dans le volume SQL.
    Push-Location $sqlDir
    try { docker compose exec -T sql rm -f $inside } finally { Pop-Location }
}
if (-not (Test-Path $target) -or (Get-Item $target).Length -eq 0) { throw "Fichier absent ou vide : $target" }
$size = [math]::Round((Get-Item $target).Length / 1MB, 2)
Write-Host "OK   $target ($size Mo)"

Write-Host ''
Write-Host "Sauvegarde prete : $target"
Write-Host 'Elle contient toutes les donnees de la base : gardez-la hors de Git et de tout partage.'
