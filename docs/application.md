[← Retour au README](../README.md)

# Lancer l'application

Dans **toutes** les boîtes, l'application écoute sur les mêmes ports : **4200** pour Angular, **5075** pour l'API. Sur Windows, on l'ouvre par le **nom de la boîte** :

| Pour | Dans la boîte | Dans le navigateur Windows | En secours |
|---|---|---|---|
| l'interface Angular | `0.0.0.0:4200` | `http://monprojet.localhost` | `http://localhost:<UI_PORT>` |
| l'API .NET | `0.0.0.0:5075` | `http://api.monprojet.localhost` | `http://localhost:<API_PORT>` |

```
 navigateur ──► monprojet.localhost ──► proxy (127.0.0.1:80) ──► 127.0.0.1:UI_PORT ──► passerelle ──► dev:4200 (ng serve)
            ──► api.monprojet.localhost ─────────────────────► 127.0.0.1:API_PORT ─► passerelle ──► dev:5075 (dotnet run)
```

- **Le proxy par nom** est un conteneur Caddy, `devkit-proxy`, partagé par toutes les boîtes du poste et publié sur `127.0.0.1:80`. `create_box.ps1` y inscrit chaque boîte. Les navigateurs envoient déjà `*.localhost` vers `127.0.0.1`, sans fichier `hosts`. (PowerShell, lui, ne résout pas ces noms : `Invoke-WebRequest http://monprojet.localhost` échoue, `curl.exe` fonctionne.)
- **`UI_PORT` et `API_PORT`** du `.env` sont les ports Windows de la boîte, choisis à la création pour ne pas se chevaucher. Le proxy les vise. Vous n'avez plus à les connaître, sauf si le port 80 est pris sur le poste : `create_box.ps1` le signale, et il reste ces ports.
- **Une application n'est visible depuis Windows que si elle écoute sur `0.0.0.0`.** Avec `localhost`, la valeur par défaut d'Angular et de .NET, elle n'accepte que les connexions venues de la boîte elle-même, et la passerelle est refusée.

## Commandes

Dans un terminal de la boîte, les mêmes dans toutes les boîtes :

```bash
# Interface Angular
cd /workspace/<depot>/<dossier-ui>
npx ng serve --host 0.0.0.0 --port 4200

# API .NET (autre terminal)
cd /workspace/<depot>/<ProjetApi>
dotnet run --urls http://0.0.0.0:5075
```

Avec VS Code, la configuration F5 « API + Angular » du kit passe déjà ces options. Copiez `C:\dev\monprojet\vscode\launch.json` et `tasks.json` dans le `.vscode\` du dépôt. Vérifiez les noms de dossier et de projet.

Comme les ports sont les mêmes partout, vous pouvez aussi les écrire dans un script `npm` du dépôt (`"box": "ng serve --host 0.0.0.0 --port 4200"`). Évitez en revanche `0.0.0.0` dans `angular.json` ou `launchSettings.json` : ces fichiers servent aussi aux collègues qui travaillent hors boîte.

## Le front qui appelle l'API

Le navigateur tourne sur Windows, en **http** : ni le proxy ni la passerelle ne transmettent les ports HTTPS de .NET (7xxx).

- **Le plus simple** : un proxy Angular. Le navigateur ne parle qu'à `monprojet.localhost`, et `ng serve` relaie les appels vers l'API, dans la boîte. Il n'y a pas de règle CORS à prévoir. Dans `proxy.conf.json` : `"/api": { "target": "http://localhost:5075" }`.
- **Sinon**, si le front appelle l'API en direct (`environment.ts`) : mettez `http://api.monprojet.localhost` et autorisez l'origine `http://monprojet.localhost` dans la politique CORS de l'API.
- **Keycloak** : déclarez `http://monprojet.localhost/*` dans les *Valid redirect URIs* du client, et `http://monprojet.localhost` dans ses *Web origins*. L'adresse de retour (`redirect_uri`) de l'application doit être la même.

## Ça ne répond pas ?

Vérifiez depuis un terminal de la boîte, en passant par le nom réseau de la boîte (`dev`), comme la passerelle :

```bash
curl --noproxy '*' -sS -o /dev/null -w '%{http_code}\n' http://dev:4200
```

| Résultat | Signification |
|---|---|
| Un code HTTP (200, 403, 404, 500…) | L'application écoute au bon endroit. Le problème est ailleurs : URL, front, CORS. |
| `Connection refused` | Rien n'écoute sur ce port avec `0.0.0.0`. Vérifiez `--host 0.0.0.0 --port 4200` / `--urls http://0.0.0.0:5075`. |

Pour voir où l'application écoute vraiment, regardez son message de démarrage : `Local: http://localhost:4200/` pour Angular, `Now listening on: http://...` pour .NET. Si on y lit `localhost` seul, ou un autre port que 4200 ou 5075, c'est la cause.

Côté Windows :

| Symptôme sur `http://monprojet.localhost` | Cause |
|---|---|
| « Aucune boîte publiée sous ce nom » | La boîte n'est pas inscrite au proxy. Depuis son dossier : `powershell -ExecutionPolicy Bypass -File proxy.ps1`. |
| `502` | Le proxy est là, mais rien ne répond derrière : application arrêtée, ou boîte arrêtée. |
| Le navigateur ne joint rien | Proxy arrêté : relancez `proxy.ps1`, qui le redémarre. |

Pour changer `UI_PORT` ou `API_PORT` : modifiez `.env`, `docker compose up -d` puis `proxy.ps1`, depuis le dossier de la boîte. Seule la passerelle est recréée. Le nouveau port doit être libre sur Windows.

## Boîte créée avant les ports fixes

Une boîte créée avec une version antérieure du kit transmet au même numéro de port (`dev:<UI_PORT>`). Pour la passer aux ports fixes, depuis son dossier :

1. Dans `compose.yaml`, service `gateway` : retirez le bloc `environment` (`UI_PORT`, `API_PORT`) et remplacez les deux ports par `"127.0.0.1:${UI_PORT}:4200"` et `"127.0.0.1:${API_PORT}:5075"`.
2. Copiez depuis le kit `kit\templates\app\gateway\Dockerfile` vers `gateway\`, `kit\lib\common.ps1` vers `lib\`, `kit\check.ps1` et `kit\proxy.ps1` vers le dossier de la boîte.
3. Dans `vscode\launch.json` (et le `.vscode\` du dépôt) : `--port 4200` et `--urls http://0.0.0.0:5075`.
4. `docker compose up -d --build gateway`, puis `proxy.ps1` et `check.ps1`.
