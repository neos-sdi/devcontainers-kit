# Execute dans la boite par check.ps1.
fails=0
point() { if [ "$2" = 0 ]; then echo "OK   $1"; else echo "KO   $1"; fails=$((fails+1)); fi; }
code() { curl -m 15 -sS -o /dev/null -w "$1" "$2" 2>/dev/null; }

[ "$(whoami)" = dev ];                                         point "utilisateur ordinaire" $?
[ -z "$(ls -A /mnt 2>/dev/null)" ];                            point "pas de disque Windows dans /mnt" $?
[ ! -e /var/run/docker.sock ];                                 point "pas d acces a Docker" $?
! command -v sudo >/dev/null 2>&1;                             point "pas de sudo" $?
grep -q '^CapEff:[[:space:]]*0*$' /proc/self/status;           point "aucun pouvoir systeme" $?
[ -z "$(awk '$2=="00000000"' /proc/net/route)" ];              point "pas de route vers Internet" $?
! curl --noproxy '*' -m 5 -s -o /dev/null https://1.1.1.1;     point "acces direct a Internet bloque" $?
! curl --noproxy '*' -m 5 -s -o /dev/null http://host.docker.internal; point "Windows injoignable" $?
# Une resolution DNS externe permettrait de faire sortir des donnees dans les noms demandes.
! timeout 5 getent hosts example.com >/dev/null 2>&1;          point "pas de resolution DNS externe" $?
# API Docker de Docker Desktop (CVE-2025-9074) : la piloter, c'est sortir de la boite.
! timeout 5 bash -c '</dev/tcp/192.168.65.7/2375' 2>/dev/null; point "API Docker injoignable" $?
[ "$(code '%{http_connect}' https://example.com)" = 403 ];     point "site non autorise refuse" $?
[ "$(code '%{http_code}' https://api.nuget.org/v3/index.json)" = 200 ]; point "NuGet joignable" $?
[ "$(code '%{http_code}' https://registry.npmjs.org/)" = 200 ];  point "npm joignable" $?
if [ "${HAS_DB:-1}" = 1 ]; then
  timeout 5 bash -c '</dev/tcp/sql/1433' 2>/dev/null;          point "SQL Server joignable" $?
else
  ! timeout 5 bash -c '</dev/tcp/sql/1433' 2>/dev/null;        point "SQL Server injoignable (boite sans base)" $?
fi
exit $fails
