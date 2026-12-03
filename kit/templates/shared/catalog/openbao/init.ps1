# OpenBao : initialisation (une seule cle), descellement, moteur kv v2 sous secret/.
param([string]$Dir)

$envFile = Join-Path $Dir '.env'
if ((Get-BaoState $Dir) -eq 'uninitialized') {
    Push-Location $Dir
    try { $json = (docker compose exec -T openbao bao operator init -key-shares=1 -key-threshold=1 -format=json) -join "`n" } finally { Pop-Location }
    if ($LASTEXITCODE -ne 0) { throw 'Initialisation d OpenBao en echec.' }
    $init = $json | ConvertFrom-Json
    $text = Read-Text $envFile
    $text = Set-EnvValue $text 'BAO_UNSEAL_KEY' "'$($init.unseal_keys_b64[0])'"
    $text = Set-EnvValue $text 'BAO_ROOT_TOKEN' "'$($init.root_token)'"
    Write-Lf $envFile $text
    Remove-Variable json, init, text
}
Unlock-Bao $Dir
$mounts = Invoke-BaoRoot $Dir 'bao secrets list -format=json' 'Lecture des moteurs OpenBao impossible.'
if (-not (($mounts -join "`n" | ConvertFrom-Json).PSObject.Properties.Name -contains 'secret/')) {
    Invoke-BaoRoot $Dir 'bao secrets enable -path=secret kv-v2 >/dev/null' 'Activation du moteur kv d OpenBao impossible.' | Out-Null
}
Write-Host 'OK   OpenBao : initialise, descelle, moteur secret/ (kv v2)'
