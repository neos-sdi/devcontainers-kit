# DevContainersKit : boîtes de développement isolées

## Introduction

Ce kit sert à développer une application .NET et Angular dans une **boîte Docker isolée**. Des agents de code comme Claude Code ou GitHub Copilot peuvent y travailler sans risque pour le poste Windows.

Dans la boîte, un agent :

- **ne voit pas vos fichiers Windows**, car aucun dossier du PC n'y est monté ;
- **ne sort sur Internet que vers une liste de sites autorisés** : paquets NuGet et npm, documentation, et les services de l'agent ;
- **n'accède qu'à ses propres comptes** dans les services partagés (SQL Server, Postgres, Keycloak, OpenBao, SonarQube…), s'il y est relié ;
- **n'a pas les droits d'administrateur** : utilisateur ordinaire, sans `sudo` ni accès à Docker.

Le code vit dans un volume Docker, propre à chaque boîte. Vous le clonez à la main dans la boîte, puis vous le modifiez depuis VS Code, qui s'attache à la boîte.

**Prérequis** :

- Windows 10 ou 11 ;
- Docker Desktop en mode conteneurs Linux (WSL 2) ;
- VS Code avec l'extension **Dev Containers** ;
- Windows PowerShell 5.1, livré avec Windows.

**En bref**, depuis le dossier du kit :

```powershell
powershell -ExecutionPolicy Bypass -File create_box.ps1 -Name monprojet -Path C:\dev -Git github
```

C'est tout pour une boîte seule. Si elle a besoin d'une base ou d'un fournisseur d'identité, voir « Partager des services entre boîtes ».

## Comment ça marche

Le kit produit deux sortes de dossiers, chacun autonome : tout ce qu'il faut pour le faire tourner est dedans.

| Dossier | Créé par | Contient |
|---|---|---|
| **Une boîte** (`C:\dev\monprojet`) | `create_box.ps1` | la boîte (.NET 10, Node 24), sa passerelle vers Internet, ses scripts |
| **Les services partagés** (`C:\dev\shared`), facultatif | `create_shared.ps1` | les services choisis dans le catalogue (SQL Server, Postgres, Keycloak, OpenBao, SonarQube), et `attach_box.ps1` pour y relier des boîtes |

```
 Windows (votre poste)
 │
 │  127.0.0.1 seulement : rien n'est ouvert au réseau local
 │
 ├── navigateur ──► 127.0.0.1:4200 / 5075 ─────────────────────┐
 ├── SSMS, admin ─► 127.0.0.1:14333 / 15432 / 18080 / ...    ┐  │
 └── VS Code ─────► (Dev Containers)                        │  │
                                                            │  │
 ┌─────────────── Docker ──────────────────────────────────────────────────────┐
 │                                                          │  │              │
 │   ┌─ shared (facultatif) ──────────────────────────┐     │  │              │
 │   │  SQL Server, Postgres, Keycloak, OpenBao...    │◄────┘  │              │
 │   │  un compte par boîte : alpha_app, beta_app...  │        │              │
 │   └───┬──────────────┬─────────────────────────────┘        │              │
 │       │ dev-alpha    │ dev-beta   (réseaux internes, sans Internet)        │
 │       │              │                                      │              │
 │   ┌───┴─ alpha ──────┼─────────────────┐                    │              │
 │   │  boîte (dev)     │      passerelle ◄────────────────────┘              │
 │   │  code, agents ───┼────► (Squid) ──────────────► Internet               │
 │   │  volumes alpha-code, alpha-home    │      liste de sites autorisés     │
 │   └──────────────────┼─────────────────┘                                   │
 │                  ┌───┴─ beta ─── (même chose) ─┐                           │
 │                  └─────────────────────────────┘                           │
 └────────────────────────────────────────────────────────────────────────────┘
```

Les cloisonnements :

| Frontière | Ce qui l'assure |
|---|---|
| **Boîte ↔ fichiers Windows** | Aucun dossier Windows monté. Le code est dans le volume `<boîte>-code`. |
| **Boîte ↔ Internet** | La boîte est sur un réseau interne, sans route vers Internet. Elle sort par sa passerelle, qui n'accepte que les domaines de `gateway\allowed-domains.txt`, en HTTPS. |
| **Boîte ↔ Windows et réseau local** | La passerelle refuse les adresses privées. `host.docker.internal` est injoignable. |
| **Boîte ↔ autres boîtes** | Chaque boîte a son réseau interne (`dev-<boîte>`). Les boîtes ne se voient pas. |
| **Boîte ↔ services partagés** | La boîte ne joint que les services qui lui sont reliés, par son réseau interne, avec des comptes limités à elle : base et login SQL `<boîte>_app`, base et rôle Postgres `<boîte>_app`, realm Keycloak `<boîte>`, chemin OpenBao `secret/<boîte>/*`, projet SonarQube `<boîte>`. |
| **Boîte ↔ système** | Utilisateur `dev` sans `sudo`, aucun privilège Linux (`cap_drop: ALL`, `no-new-privileges`), pas d'accès à Docker. |
| **Ports ↔ réseau local** | Tous les ports (interface, API, proxy par nom, administration des services partagés) sont publiés sur `127.0.0.1` seulement. |
| **Secrets** | Les mots de passe du kit sont générés au hasard, rangés dans des fichiers `.env`, jamais affichés ni passés dans une ligne de commande. Ceux de l'application sont dans les user-secrets de la boîte (voir « Gérer les secrets de l'application »). |

`check.ps1` contrôle ces frontières : 22 points, plus un pour le proxy par nom et un par service partagé. Les scripts le lancent eux-mêmes à la fin de chaque changement.

### Lancer un script

Tous les scripts se lancent depuis une fenêtre PowerShell, ainsi :

```powershell
powershell -ExecutionPolicy Bypass -File <script>.ps1 <paramètres>
```

| Script | Se lance depuis |
|---|---|
| `create_box.ps1`, `create_shared.ps1` | le dossier du kit |
| `check.ps1`, `agents.ps1`, `proxy.ps1`, `configure_vscode.ps1`, `configure_plugins_vscode.ps1` | le dossier d'une boîte |
| `attach_box.ps1`, `unseal.ps1` | le dossier des services partagés |

Chaque script :

- vérifie avant d'agir ;
- s'arrête à la première erreur ;
- peut être relancé après une correction.

---

## Créer une boîte

Depuis le dossier du kit :

```powershell
powershell -ExecutionPolicy Bypass -File create_box.ps1 -Name monprojet -Path C:\dev -Git github
```

| Paramètre | Par défaut | Rôle |
|---|---|---|
| `-Name` | (obligatoire) | Nom de la boîte : dossier, conteneurs, volumes. 2 à 30 minuscules ou chiffres, en commençant par une lettre. |
| `-Path` | le dossier courant | Dossier parent où créer `<nom>\`. |
| `-Git` | `none` | Domaine Git à ouvrir pour cloner : `github` (github.com), `ghe` (GitHub Enterprise, `*.ghe.com`), `azure` (dev.azure.com), `gitlab` (gitlab.com) ou `none`. |
| `-GitHost` | | Avec `-Git ghe` : `mon-entreprise.ghe.com` (obligatoire), repris aussi pour Copilot (`GITHUB_HOST`). Avec `-Git gitlab` : domaine d'un GitLab auto-hébergé, `gitlab.com` par défaut. |
| `-UiPort` | premier libre à partir de 4200 | Port de l'interface Angular sur Windows, visé par le proxy par nom. Dans la boîte, c'est toujours 4200. |
| `-ApiPort` | premier libre à partir de 5075 | Port de l'API sur Windows, visé par le proxy par nom. Dans la boîte, c'est toujours 5075. |
| `-ApiProject` | `MonProjet.Api` | Dossier et nom du projet API, pour `vscode\launch.json`. |
| `-UiFolder` | `mon-ui` | Dossier Angular, pour `vscode\launch.json`. |

Ce que fait le script :

1. **Vérifie** que le dossier et les noms Docker sont libres et que les ports sont disponibles.
2. **Crée `C:\dev\monprojet`** à partir du modèle, avec ses scripts et son `.env` (ports, jetons).
3. **Construit et démarre la boîte et sa passerelle.** La première fois, cela prend plusieurs minutes. Publie ensuite la boîte sous `http://monprojet.localhost` (voir « Lancer l'application »).
4. **Contrôle l'isolation** (22 points).
5. **Prépare la connexion VS Code** avec `configure_plugins_vscode.ps1`, puis affiche les adresses.

Si le script s'arrête sur « Le réseau Docker dev-monprojet existe déjà, sans conteneur » : c'est le reste d'une ancienne boîte du même nom, reliée aux services partagés puis supprimée sans `docker network rm` (voir « Supprimer une boîte »). Si cette boîte n'existe plus, lancez `docker network rm dev-monprojet`, puis relancez `create_box.ps1`.

Le dossier créé :

```
monprojet\
  LISEZMOI.md               mode d'emploi de la boîte
  compose.yaml  Dockerfile  la boîte et son réseau interne sans Internet
  gateway\                  passerelle : allowed-domains.txt, squid.conf
  agents\                   Claude Code, GitHub Copilot (activés par agents.ps1)
  vscode\                   launch.json, tasks.json à copier dans le dépôt
  .env  .gitignore          ports et jetons : secret, ignoré par Git
  check.ps1  agents.ps1  proxy.ps1  configure_vscode.ps1  configure_plugins_vscode.ps1  lib\
  shared.yaml               accès aux services partagés (ajouté par attach_box.ps1)
```

La boîte contient :

- .NET 10 SDK et `dotnet-ef` ;
- Node 24 et npm ;
- Chromium pour Playwright ;
- Git, GitHub CLI et Azure CLI.

Pour travailler dans la boîte, voir « Se connecter avec VS Code ».

### Versionner le dossier d'une boîte

Les fichiers de la boîte méritent d'être versionnés : surtout `gateway\allowed-domains.txt`, et vos ajouts au `compose.yaml` ou au `Dockerfile`. Cela permet de voir ce qui a été ouvert à une boîte, et quand.

- Le `.gitignore` de la boîte garde `.env` hors de Git. Si le dossier est créé dans un dépôt Git qui ne l'ignorerait pas, `create_box.ps1` s'arrête avant d'écrire.
- `check.ps1` ajoute alors un point : `.env` ne doit être ni suivi par Git, ni pouvoir l'être. Un `.env` ajouté avec `git add -f` est signalé.
- **Un dépôt privé seulement** : `allowed-domains.txt` peut révéler des noms internes (GitHub Enterprise, SonarQube, flux de paquets).
- **Jamais cloné dans une boîte** : un agent ne doit pas pouvoir proposer de changement à ses propres barrières.

## Partager des services entre boîtes

Un dossier autonome de services partagés, auquel on relie ensuite des boîtes. Les services sont choisis dans le **catalogue du kit** (`kit\templates\shared\catalog`). Depuis le dossier du kit :

```powershell
powershell -ExecutionPolicy Bypass -File create_shared.ps1 -Path C:\dev
```

Sans `-Services`, le script affiche le catalogue et demande lesquels installer, par numéro ou par nom (Entrée : tous). Il crée **`C:\dev\shared`** et y démarre les services choisis :

| Service | Image | Depuis une boîte reliée | Depuis Windows |
|---|---|---|---|
| `sql` : SQL Server 2022 Developer | `mssql/server:2022-CU28` | `sql,1433` | `127.0.0.1,<SQL_PORT>` (14333 et suivants) |
| `postgres` : PostgreSQL 17 | `postgres:17.12` | `postgres:5432` | `127.0.0.1:<PG_PORT>` (15432 et suivants) |
| `keycloak` : Keycloak 26 (mode développement) | `keycloak:26.8.2` | `http://keycloak:8080` | `http://localhost:<KC_PORT>` (18080 et suivants) |
| `openbao` : OpenBao 2 | `openbao:2.7.3` | `http://openbao:8200` | `http://localhost:<BAO_PORT>` (18200 et suivants) |
| `sonarqube` : SonarQube Community Build (ajoute `postgres`) | `sonarqube:26.11-community` | `http://sonarqube:9000` | `http://localhost:<SONAR_PORT>` (19000 et suivants) |

| Paramètre | Par défaut | Rôle |
|---|---|---|
| `-Name` | `shared` | Nom du dossier et préfixe des noms Docker. |
| `-Path` | le dossier courant | Dossier parent. |
| `-Services` | choix demandé | Services du catalogue, par exemple `sql,keycloak`, ou `all`. Les services dont ils dépendent sont ajoutés d'office. |
| `-Add` | | Services à ajouter à un dossier existant : `create_shared.ps1 -Path C:\dev -Add sonarqube`. Les secrets, les données et les boîtes reliées sont gardés. |
| `-Ports` | premier libre | Ports d'administration sur Windows (`127.0.0.1`), par service : `sql=14400,sonarqube=19100`. |

Les mots de passe d'administration sont générés dans `shared\.env` : `sa` pour SQL Server, `postgres` pour Postgres, `admin` pour Keycloak et SonarQube, et, pour OpenBao, la clé de descellement et le jeton root. À la première installation :

- OpenBao est initialisé, descellé, et son moteur `secret/` (kv v2) est activé ;
- SonarQube reçoit sa base dans Postgres, le mot de passe par défaut d'`admin` est remplacé, et la connexion est exigée pour tout consulter.

Pour administrer SQL Server avec SSMS ou Azure Data Studio : serveur `127.0.0.1,<SQL_PORT>`, compte `sa` avec `MSSQL_SA_PASSWORD` de `shared\.env`, et cocher « Faire confiance au certificat du serveur ».

Le dossier créé :

```
shared\
  LISEZMOI.md            mode d'emploi, écrit pour les services installés
  compose.yaml           socle : nom du projet Docker, réseau d'administration
  services\<service>\    un dossier par service, copié du catalogue (compose.yaml modifiable, gardé à la relance)
  networks\<boîte>.yaml  branchement des services sur le réseau d'une boîte (attach_box.ps1)
  boxes\<boîte>.env      identifiants créés pour une boîte : secret
  .env  .gitignore       ports, mots de passe d'administration, liste COMPOSE_FILE : secret, ignoré par Git
  attach_box.ps1  unseal.ps1  lib\
```

### Relier une boîte

Depuis `C:\dev\shared` :

```powershell
powershell -ExecutionPolicy Bypass -File attach_box.ps1 -Box C:\dev\monprojet
```

`-Services sql,keycloak` relie seulement une partie des services. Le script :

1. **Rend le réseau `dev-monprojet` indépendant** des deux compose : la boîte est arrêtée une fois, son code et son home sont gardés.
2. **Branche les services choisis sur ce réseau**, sous leur nom : `sql`, `postgres`, `keycloak`, `openbao`, `sonarqube`. Tous les services partagés sont coupés quelques secondes.
3. **Crée un compte limité à la boîte dans chaque service :**
   - SQL Server : base et login `monprojet_app`, propriétaire de sa base (migrations Entity Framework), qui peut créer des bases de tests, mais ni lire ni supprimer celles des autres ;
   - Postgres : base et rôle `monprojet_app`, sans accès aux autres bases ;
   - Keycloak : realm `monprojet`, avec son administrateur `monprojet-admin` ;
   - OpenBao : policy limitée à `secret/monprojet/*` et jeton périodique ;
   - SonarQube : projet privé `monprojet` et jeton d'analyse limité à ce projet.

   Les identifiants sont gardés dans `shared\boxes\monprojet.env` : une relance reprend les mêmes (les jetons sont remplacés).
4. **Écrit `shared.yaml` et les identifiants dans le `.env` de la boîte**, ajoute les services à `NO_PROXY`, puis redémarre la boîte.
5. **Contrôle le cloisonnement** :
   - le rôle Postgres n'ouvre pas les autres bases ;
   - le jeton OpenBao ne lit pas les secrets d'une autre boîte ;
   - le jeton SonarQube n'administre rien et ne crée pas de projet ;
   - `check.ps1` vérifie les droits SQL et l'accès à chaque service.

Dans la boîte, l'application trouve ces variables :

| Service | Variables |
|---|---|
| SQL Server | `ConnectionStrings__DefaultConnection`, `TEST_SQL_SERVER` |
| Postgres | `ConnectionStrings__Postgres` |
| Keycloak | `KEYCLOAK_URL`, `KEYCLOAK_REALM`, `KEYCLOAK_ISSUER`, `KEYCLOAK_ADMIN_USER`, `KEYCLOAK_ADMIN_PASSWORD` |
| OpenBao | `BAO_ADDR`, `BAO_TOKEN` |
| SonarQube | `SONAR_HOST_URL`, `SONAR_PROJECT_KEY`, `SONAR_TOKEN` |

Pour analyser le code .NET depuis la boîte :

```bash
dotnet tool install --global dotnet-sonarscanner
dotnet sonarscanner begin /k:"$SONAR_PROJECT_KEY" /d:sonar.host.url="$SONAR_HOST_URL" /d:sonar.token="$SONAR_TOKEN"
dotnet build
dotnet sonarscanner end /d:sonar.token="$SONAR_TOKEN"
```

### À savoir

- **Après un redémarrage du PC ou de Docker Desktop**, lancez `unseal.ps1` depuis `shared`. OpenBao se rescelle à chaque redémarrage de son conteneur.
- **Keycloak émet ses jetons au nom de `http://localhost:<KC_PORT>`**, l'adresse vue par le navigateur Windows. L'API de la boîte lit les métadonnées par `http://keycloak:8080` et doit accepter l'émetteur `KEYCLOAK_ISSUER`.
- **Le jeton OpenBao expire s'il n'est pas renouvelé pendant 32 jours.** Relancez alors `attach_box.ps1`.
- **SonarQube peut prendre jusqu'à 4 Go de mémoire** (plafond réglable par `SONAR_MEM_LIMIT` dans `shared\.env`, par exemple `3g`) et une à deux minutes pour démarrer.
- **Détacher un service se fait à la main**, dans l'ordre donné par `shared\LISEZMOI.md`. `attach_box.ps1` refuse de retirer un service déjà relié.
- **Sauvegardes** : pas de script. Utilisez SSMS (sauvegarde « copy-only ») ou `pg_dump` depuis Windows, et gardez les fichiers hors de Git.
- **Ni `shared` ni ses `.env` ne doivent entrer dans une boîte ou dans un dépôt cloné dedans.**

### Ajouter un service au catalogue

Un service du catalogue est un dossier `kit\templates\shared\catalog\<service>\`. Le nom du dossier est aussi le nom du service dans Docker, et celui sous lequel les boîtes le joignent : minuscules, chiffres et tirets. Aucun script du kit n'est à modifier : le service apparaît dans le choix de `create_shared.ps1`, et `-Add <service>` l'ajoute à un dossier existant.

| Fichier | Obligatoire | Rôle |
|---|---|---|
| `compose.yaml` | oui | Le ou les conteneurs du service. |
| `service.psd1` | oui | Sa description : port, secrets, dépendances, accès des boîtes. |
| `init.ps1` | non | Préparation après le démarrage, relancée à chaque `create_shared.ps1` : doit pouvoir être rejouée. |
| `start.ps1` | non | Après chaque démarrage (`create_shared.ps1`, `unseal.ps1`, `attach_box.ps1`) : par exemple, desceller OpenBao. |
| `attach.ps1` | non | Ce qu'il faut créer pour une boîte, et les variables à lui donner. Sans lui, la boîte joint le service sans compte. |
| `verify.ps1` | non | Contrôle du cloisonnement de la boîte, après `attach.ps1`. |

Les autres fichiers du dossier (script SQL, fonctions communes aux scripts) sont copiés avec lui.

**`compose.yaml`** suit les règles des autres services :

```yaml
services:
  monservice:                      # même nom que le dossier
    image: editeur/image:1.2.3     # version exacte, jamais latest
    hostname: monservice
    restart: unless-stopped
    environment:
      MOT_DE_PASSE: ${MONSERVICE_PASSWORD:?Lancer create_shared.ps1}
    ports:
      - "127.0.0.1:${MONSERVICE_PORT:?Lancer create_shared.ps1}:8080"   # 127.0.0.1 obligatoire
    volumes:
      - monservice-data:/data
    networks:
      - admin                      # réseau d'administration ; attach_box.ps1 ajoute ceux des boîtes
    cap_drop:
      - ALL
    security_opt:
      - no-new-privileges:true
    healthcheck:                   # create_shared.ps1 attend qu'il soit sain
      test: ["CMD-SHELL", "..."]

volumes:
  monservice-data:
    name: ${SHARED_NAME}-monservice-data   # <dossier>-<service>-data
```

Jamais de dossier Windows monté, de `docker.sock` ni de `privileged`. `create_shared.ps1` s'arrête si un port est publié ailleurs que sur `127.0.0.1`.

**`service.psd1`** :

```powershell
@{
    Label       = 'Mon service'                     # nom affiché
    Description = 'Ce qu il fait, en une ligne'     # affiché dans le choix de create_shared.ps1
    Order       = 60                                # rang dans les listes
    Port        = @{ Key = 'MONSERVICE_PORT'; From = 19100; Inner = 8080 }   # variable, premier port essayé, port du conteneur
    Secrets     = @('MONSERVICE_PASSWORD')          # générés dans .env s'ils manquent, jamais remplacés
    Requires    = @('postgres')                     # services installés avec lui
    Box         = @{ Port = 8080; Check = '/health' }   # accès des boîtes ; Check : 'tcp' ou un chemin HTTP qui répond 200
                                                    # Box.Label (facultatif) : libellé du point de check.ps1, « <Label> joignable » par défaut
    Windows     = 'http://localhost:{port}'         # LISEZMOI.md : adresse depuis Windows
    FromBox     = 'http://monservice:8080'          # LISEZMOI.md : adresse depuis une boîte
    Admin       = 'admin, MONSERVICE_PASSWORD de .env'
    Accounts    = 'compte <boite> de Mon service'   # LISEZMOI.md : ce que attach.ps1 crée
    Notes       = @('Ligne ajoutée à « A savoir » du LISEZMOI.md.')
}
```

Seuls `Label` et `Description` sont obligatoires. **Sans `Box`, le service est un outil d'administration** : il n'est relié à aucune boîte et ne se voit que depuis Windows. Avec `Box`, `check.ps1` vérifie qu'il est joignable des boîtes reliées et injoignable des autres.

**Les scripts** reçoivent ces paramètres, et peuvent utiliser les fonctions de `shared\lib\common.ps1` et `shared\lib\shared.ps1` : `Get-EnvValue`, `Invoke-InService`, `Invoke-PgAdmin`, `Get-BoxSecret`...

| Script | Paramètres | Retourne |
|---|---|---|
| `init.ps1`, `start.ps1` | `-Dir` : dossier partagé | rien |
| `attach.ps1` | `-Shared` : dossier partagé, `-Name` : nom de la boîte, `-CredFile` : `boxes\<boîte>.env` | `@{ Env = [ordered]@{ CLE = 'valeur' }; Yaml = @('VARIABLE: ${CLE}') }` : `Env` va dans le `.env` de la boîte, `Yaml` dans son `shared.yaml` |
| `verify.ps1` | les mêmes | une phrase si tout va bien, `throw` sinon |

Règles à garder :

- **Un compte par boîte, limité à elle.** Un identifiant d'administration n'entre jamais dans une boîte.
- **Les secrets ne passent jamais dans une ligne de commande** : `Invoke-InService` les envoie par l'entrée standard ; pour une API HTTP, dans l'en-tête ou le corps de la requête.
- **Identifiants générés avec `Get-BoxSecret`** : gardés dans `boxes\<boîte>.env`, une relance reprend les mêmes.
- **Chaque script doit pouvoir être relancé** sans rien casser.

Exemples complets dans le catalogue : `postgres` (base et rôle par boîte), `openbao` (initialisation, descellement) et `sonarqube` (dépendance à Postgres, appels à une API HTTP).

## Cloner le dépôt

Le domaine Git doit être ouvert : `-Git github`, `ghe`, `azure` ou `gitlab` à la création, sinon voir « Ouvrir un site à la boîte ».

Dans un terminal de la boîte (VS Code, ou `docker compose exec dev bash` depuis `C:\dev\monprojet`) :

```bash
git config --global user.name "Prénom Nom"
git config --global user.email "vous@exemple.com"
git config --global credential.helper store
cd /workspace
git clone https://github.com/proprietaire/depot.git
```

Au premier accès, Git demande un identifiant et un mot de passe :

| Hôte | Identifiant | Mot de passe |
|---|---|---|
| GitHub | votre identifiant GitHub | jeton *fine-grained* limité à ce dépôt, *Contents: Read and write*, expiration courte |
| GitHub Enterprise (`*.ghe.com`) | votre identifiant sur l'entreprise | jeton *fine-grained* comme pour GitHub, créé sur `mon-entreprise.ghe.com` |
| Azure DevOps | n'importe quel texte | jeton (PAT) *Code: Read & write*, limité à l'organisation, expiration courte |
| GitLab | votre identifiant GitLab | jeton d'accès de projet (*Project access token*), rôle *Developer*, portées `read_repository` et `write_repository`, expiration courte |

Ne donnez jamais votre vrai mot de passe. Un jeton Azure DevOps ouvre tous les dépôts de l'organisation.

La question est posée dans le terminal : le kit règle la boîte avec `git.terminalAuthentication` à `false`. Sans ce réglage, VS Code pose la question dans une petite barre en haut de sa fenêtre, facile à manquer, et le clone semble bloqué sur `Cloning into...`. Si c'est le cas, faites Ctrl+C puis relancez avec `GIT_ASKPASS= git clone ...`.

Le jeton est enregistré dans `/home/dev/.git-credentials`, dans le volume `<boîte>-home`. Il reste après un redémarrage ou une reconstruction, et ne se retape qu'à son expiration.

Protégez `main` côté serveur, pour qu'un agent ne puisse pas y pousser directement :

- sur GitHub et GitHub Enterprise, avec une règle de protection de branche ;
- sur Azure DevOps, avec une stratégie de branche ;
- sur GitLab, avec une branche protégée (*Allowed to push and merge* : *No one*).

Ensuite : « Gérer les secrets de l'application », puis « Lancer l'application ».

## Gérer les secrets de l'application

En dev, une API .NET lit ses secrets (clés d'API, mots de passe de services, identifiants d'application) dans les **user-secrets**, un fichier JSON rangé en dehors du dépôt :

| | Emplacement |
|---|---|
| Windows (Visual Studio) | `%APPDATA%\Microsoft\UserSecrets\<UserSecretsId>\secrets.json` |
| Boîte | `/home/dev/.microsoft/usersecrets/<UserSecretsId>/secrets.json` |

`<UserSecretsId>` est dans le `.csproj` de l'API (balise `<UserSecretsId>`). Le `.csproj` est versionné, donc l'identifiant est le même sur Windows et dans la boîte. Dans la boîte, le fichier est dans le volume `<boîte>-home` : il reste après un redémarrage ou une reconstruction, et il n'est jamais commité.

### Recopier les secrets de Visual Studio

Si les secrets existent déjà sur Windows, envoyez-les d'un coup dans la boîte. Dans PowerShell sur Windows, depuis `C:\dev\monprojet` :

```powershell
$OutputEncoding = New-Object Text.UTF8Encoding($false)
$id = '<UserSecretsId>'
$api = '/workspace/<depot>/<ProjetApi>'
Get-Content "$env:APPDATA\Microsoft\UserSecrets\$id\secrets.json" -Raw | docker compose exec -T dev bash -c "cd '$api' && dotnet user-secrets set"
```

Message attendu : `Successfully saved N secrets to the secret store.`

- La première ligne garde les caractères accentués intacts. Sans elle, Windows PowerShell les remplace par des `?`.
- Le JSON passe par l'entrée standard : il n'apparaît dans aucune ligne de commande et ne laisse aucun fichier temporaire dans la boîte.
- Les clés imbriquées sont aplaties (`"A": { "B": "x" }` devient `A:B`). Les clés déjà présentes dans la boîte sont remplacées, les autres sont gardées.

### Ajouter un secret à la main

Dans un terminal de la boîte :

```bash
cd /workspace/<depot>/<ProjetApi>
dotnet user-secrets init        # seulement si le .csproj n'a pas encore de UserSecretsId
read -rs v && dotnet user-secrets set "MaSection:MaCle" "$v"; unset v
```

`read -rs` attend la valeur sans l'afficher : collez-la, puis Entrée. Ne tapez jamais `dotnet user-secrets set "X" "valeur"` en clair, car la valeur resterait dans `~/.bash_history`.

### Vérifier, modifier, supprimer

| Action | Commande, depuis le dossier du projet API |
|---|---|
| Lister les clés, sans les valeurs | `dotnet user-secrets list \| cut -d= -f1` |
| Remplacer une valeur | la même commande `read -rs ...` que pour l'ajout |
| Supprimer une clé | `dotnet user-secrets remove "MaSection:MaCle"` |
| Tout supprimer | `dotnet user-secrets clear` |

Les user-secrets ne sont lus que si `ASPNETCORE_ENVIRONMENT=Development`. C'est le cas avec `dotnet run`, avec le profil `http` du `launchSettings.json` standard et avec la configuration F5 du kit. Dans le code, rien ne change : `builder.Configuration["MaSection:MaCle"]`.

### Ce qu'il faut savoir

- **Les agents de la boîte peuvent lire ces secrets.** La passerelle les empêche de les envoyer ailleurs que vers les domaines ouverts, mais ne les leur cache pas. N'utilisez que des secrets **de dev**, aux droits limités et à durée courte, jamais ceux de production. Si l'un d'eux fuit, révoquez-le.
- **Les accès aux services partagés sont déjà fournis.** Une boîte reliée par `attach_box.ps1` reçoit ses chaînes de connexion et ses identifiants (SQL, Postgres, Keycloak, OpenBao, SonarQube) en variables d'environnement. Elles passent avant les user-secrets : inutile de les y mettre.
- **Un secret qui sert à appeler un service externe** (Key Vault, Graph, une API) ne suffit pas : ouvrez aussi le domaine du service (voir « Ouvrir un site à la boîte »).
- **Pas de secret dans le front Angular.** Tout ce qui est dans le bundle est visible dans le navigateur. Faites passer l'appel par l'API.
- **Les autres jetons** ont leur place ailleurs : jeton Git, voir « Cloner le dépôt » ; jeton de flux de paquets, voir « Utiliser un flux de paquets privé » ; jeton Copilot, dans le `.env` de la boîte via `agents.ps1`.

## Lancer l'application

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

### Commandes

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

### Le front qui appelle l'API

Le navigateur tourne sur Windows, en **http** : ni le proxy ni la passerelle ne transmettent les ports HTTPS de .NET (7xxx).

- **Le plus simple** : un proxy Angular. Le navigateur ne parle qu'à `monprojet.localhost`, et `ng serve` relaie les appels vers l'API, dans la boîte. Il n'y a pas de règle CORS à prévoir. Dans `proxy.conf.json` : `"/api": { "target": "http://localhost:5075" }`.
- **Sinon**, si le front appelle l'API en direct (`environment.ts`) : mettez `http://api.monprojet.localhost` et autorisez l'origine `http://monprojet.localhost` dans la politique CORS de l'API.
- **Keycloak** : déclarez `http://monprojet.localhost/*` dans les *Valid redirect URIs* du client, et `http://monprojet.localhost` dans ses *Web origins*. L'adresse de retour (`redirect_uri`) de l'application doit être la même.

### Ça ne répond pas ?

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

### Boîte créée avant les ports fixes

Une boîte créée avec une version antérieure du kit transmet au même numéro de port (`dev:<UI_PORT>`). Pour la passer aux ports fixes, depuis son dossier :

1. Dans `compose.yaml`, service `gateway` : retirez le bloc `environment` (`UI_PORT`, `API_PORT`) et remplacez les deux ports par `"127.0.0.1:${UI_PORT}:4200"` et `"127.0.0.1:${API_PORT}:5075"`.
2. Copiez depuis le kit `kit\templates\app\gateway\Dockerfile` vers `gateway\`, `kit\lib\common.ps1` vers `lib\`, `kit\check.ps1` et `kit\proxy.ps1` vers le dossier de la boîte.
3. Dans `vscode\launch.json` (et le `.vscode\` du dépôt) : `--port 4200` et `--urls http://0.0.0.0:5075`.
4. `docker compose up -d --build gateway`, puis `proxy.ps1` et `check.ps1`.

## Ajouter ou retirer un agent de code

Deux agents sont prévus : **Claude Code** (Anthropic) et **GitHub Copilot CLI**. Ils sont installés dans la boîte, jamais sur Windows. Avant la première session d'un agent, lisez « Avant de confier une boîte à un agent ».

### Le script agents.ps1

Depuis le dossier de la boîte, qui doit tourner :

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents claude
```

| Paramètre | Rôle |
|---|---|
| `-Agents` | `claude`, `copilot`, `both` ou `none`. La valeur donne l'état voulu : un agent absent de la liste est retiré. |

Ce que fait le script :

1. **Contrôle la boîte** avant tout changement.
2. **Règle la boîte.** Il ouvre les domaines de l'agent dans la passerelle et ferme ceux des agents retirés. Pour Copilot, il demande le jeton s'il manque dans `.env`.
3. **Reconstruit la boîte.** Le code et les connexions sont gardés ; les programmes en cours sont arrêtés.
4. **Vérifie que chaque agent est présent ou absent**, selon la demande, et affiche sa version.
5. **Contrôle l'isolation**, puis met à jour les extensions VS Code de la boîte : l'extension Claude Code est ajoutée ou retirée avec l'agent.

Le script installe l'agent ; il ne le connecte pas à votre compte. La connexion se fait ensuite, une fois, comme décrit ci-dessous.

### Claude Code

**Ce qu'il faut avant**

Un des comptes suivants :

| Compte | Facturation | Connexion choisie dans `claude` |
|---|---|---|
| Abonnement Claude Pro, Max, Team ou Enterprise | compris dans l'abonnement, avec ses limites d'usage | *Claude account with subscription* |
| Compte Claude Console (API) | à l'usage, sur le compte de l'organisation Console | *Anthropic Console account* |

Avec Team ou Enterprise, l'administrateur de l'organisation doit avoir donné l'accès à Claude Code.

**Installer**

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents claude
```

Le script ouvre les domaines de la section `CLAUDE CODE` de `gateway\allowed-domains.txt` (`api.anthropic.com`, `claude.ai`, `platform.claude.com`…). La mise à jour automatique, la télémétrie et les rapports d'erreur sont coupés (`agents\claude-code.yaml`) : la version est fixée par le kit.

**Se connecter, une fois par boîte**

La boîte n'a pas de navigateur. La connexion se fait donc par un lien à ouvrir dans le navigateur Windows, puis un code à recopier dans la boîte.

1. Ouvrez un terminal dans la boîte : dans VS Code connecté à la boîte (*Terminal > New Terminal*), ou depuis le dossier de la boîte :

   ```powershell
   docker compose exec dev bash
   ```

2. Lancez l'agent :

   ```bash
   claude
   ```

3. Choisissez le thème, puis la méthode de connexion selon votre compte (tableau ci-dessus).
4. Claude affiche une adresse `https://claude.ai/...` (ou `https://platform.claude.com/...` pour la Console). Copiez-la dans le navigateur Windows et connectez-vous au compte voulu. Prenez un profil de navigateur où c'est le bon compte qui est connecté.
5. Cliquez sur **Authorize**. La page affiche un code : copiez-le, collez-le dans le terminal de la boîte, puis Entrée.
6. Claude confirme la connexion. Acceptez ensuite la confiance dans le dossier `/workspace` quand il le demande.

La connexion est gardée dans `~/.claude` de la boîte, donc dans le volume `<boîte>-home`. Elle survit aux reconstructions et à `agents.ps1`. Elle n'est partagée ni avec Windows, ni avec les autres boîtes : chaque boîte se connecte une fois.

**Dans VS Code**

Une fois VS Code connecté à la boîte, l'extension Claude Code (installée dans la boîte) apparaît dans la barre latérale. Elle utilise la même connexion que le terminal. Si elle demande de se connecter et que la page de connexion n'aboutit pas, connectez-vous une fois avec `claude` dans un terminal de la boîte comme ci-dessus, puis rechargez la fenêtre (*Developer: Reload Window*).

**Vérifier, changer de compte, se déconnecter**

| Action | Dans `claude`, dans la boîte |
|---|---|
| Voir le compte et la méthode de connexion | `/status` |
| Changer de compte | `/login` |
| Se déconnecter | `/logout` |

Pour couper l'accès sans passer par la boîte, par exemple si la boîte est suspecte : avec un abonnement, déconnectez les sessions depuis les réglages du compte sur claude.ai ; avec un compte Console, révoquez dans *API keys* la clé que Claude Code a créée à la connexion. Supprimer le volume `<boîte>-home` efface aussi la connexion côté boîte (voir « En cas de doute sur une boîte »).

**Si la connexion échoue**

- *Erreur réseau, délai dépassé* : la section `CLAUDE CODE` de `gateway\allowed-domains.txt` est restée commentée. Relancez `agents.ps1 -Agents claude` (ou `both`).
- *Le code est refusé* : il expire vite et ne sert qu'une fois. Recommencez avec `/login`.
- *Pas d'accès à Claude Code* (Team, Enterprise) : demandez l'accès à l'administrateur de l'organisation.

### GitHub Copilot CLI

**Ce qu'il faut avant**

- Un abonnement Copilot : Pro, Pro+, Business ou Enterprise. Avec Business ou Enterprise, l'organisation doit autoriser Copilot CLI dans ses stratégies Copilot.
- Le bon GitHub dans `GITHUB_HOST` du `.env` de la boîte : `github.com` par défaut, ou `mon-entreprise.ghe.com` si la boîte a été créée avec `-Git ghe`.

**Créer le jeton**

Copilot CLI ne se connecte pas par navigateur dans la boîte : il lit un jeton dans la variable `COPILOT_GITHUB_TOKEN`. Ce jeton ne donne que le droit d'utiliser Copilot, pas d'accéder à vos dépôts.

1. Sur GitHub (github.com, ou votre `mon-entreprise.ghe.com`) : photo de profil > **Settings** > **Developer settings** > **Personal access tokens** > **Fine-grained tokens** > **Generate new token**.
2. Remplissez :

   | Champ | Valeur |
   |---|---|
   | *Token name* | `copilot-<boîte>`, pour le retrouver |
   | *Resource owner* | votre compte personnel, pas une organisation |
   | *Expiration* | courte, par exemple 30 jours |
   | *Repository access* | *Public repositories* : aucun dépôt privé |
   | *Permissions* > *Account* | **Copilot Requests** : *Read-only*. Rien d'autre. |

3. **Generate token**, puis copiez le jeton `github_pat_...`. Il ne sera plus affiché.

Un jeton par boîte : vous pourrez révoquer celui d'une boîte sans toucher aux autres.

**Installer et donner le jeton**

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents copilot
```

Le script demande `Jeton (github_pat_...)` : collez-le, puis Entrée. La saisie est masquée et rien ne s'écrit dans l'historique de PowerShell. Le script refuse tout ce qui ne commence pas par `github_pat_` (un jeton *classic* `ghp_...` n'est pas accepté). Le jeton est rangé dans `COPILOT_GITHUB_TOKEN` du `.env` de la boîte, qui n'est jamais versionné, puis donné à la boîte au démarrage.

Le script ouvre aussi les domaines de Copilot : sections `GITHUB.COM` et `GITHUB COPILOT avec GitHub.com` de `gateway\allowed-domains.txt`, ou votre domaine `.mon-entreprise.ghe.com`.

**Utiliser**

Dans un terminal de la boîte :

```bash
copilot
```

Il n'y a pas d'étape de connexion : le jeton suffit. Copilot demande s'il peut faire confiance au dossier `/workspace` la première fois. Il est utilisable dans le terminal intégré de VS Code ; le kit n'installe pas d'extension VS Code pour Copilot.

**Changer ou renouveler le jeton**

Le script ne redemande pas un jeton déjà présent. Pour le remplacer, avant son expiration ou après une révocation :

1. créez un nouveau jeton comme ci-dessus ;
2. dans le `.env` de la boîte, remplacez la valeur : `COPILOT_GITHUB_TOKEN='github_pat_...'` ;
3. depuis le dossier de la boîte, `docker compose up -d` : la boîte est recréée avec le nouveau jeton ;
4. sur GitHub, supprimez l'ancien jeton (*Fine-grained tokens* > *Delete*).

Pour forcer le script à redemander le jeton, videz la valeur (`COPILOT_GITHUB_TOKEN=''`) puis relancez `agents.ps1 -Agents copilot`.

**Retirer Copilot**

`agents.ps1 -Agents claude` (ou `none`) retire Copilot de la boîte, mais laisse le jeton dans `.env` et le signale. S'il ne sert plus : supprimez-le sur GitHub, puis videz la valeur dans `.env`.

**Si Copilot refuse de démarrer**

- *Erreur d'authentification* : jeton expiré, révoqué, ou sans la permission *Copilot Requests*. Recréez-le, puis suivez « Changer ou renouveler le jeton ».
- *Pas d'accès à Copilot* : pas d'abonnement, ou Copilot CLI non autorisé par l'organisation.
- *Erreur réseau* : `GITHUB_HOST` ne correspond pas au GitHub du jeton, ou les domaines Copilot sont commentés. Relancez `agents.ps1 -Agents copilot`.

### Les deux agents

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Agents both
```

Les deux connexions sont indépendantes : suivez les deux parties ci-dessus. Le jeton Copilot n'est demandé que s'il manque.

## Avant de confier une boîte à un agent

Dans sa boîte, l'agent peut tout faire : c'est voulu. Les vrais risques sont ailleurs : ce qu'il peut casser ou emporter **en dehors** de la boîte, par erreur ou parce qu'il a lu une instruction piégée (README, issue, paquet). Ces réglages se font une fois et ne gênent pas le travail.

**Une fois par dépôt**

- [ ] **Protéger `main`** : pas de push direct, pas de force-push, pas de suppression. Sur GitHub, avec une règle de protection de branche (ou un *ruleset*). Sur Azure DevOps, avec une stratégie de branche. Sur GitLab, avec une branche protégée, sans *force push*. Les autres branches peuvent rester libres.
- [ ] **Jeton Git minimal** : limité à ce dépôt, *Contents: Read and write*, expiration courte. Sur GitHub, **jamais la permission *Workflows*** : sans elle, l'agent ne peut pas pousser une modification de `.github/workflows`.
- [ ] **CI sans secrets sur les branches de l'agent.** Une branche poussée par l'agent peut lancer le pipeline, donc son code, avec les secrets du pipeline.
  - Azure Pipelines : un YAML **sans `trigger:` se déclenche sur toutes les branches**. Écrivez `trigger: { branches: { include: [ main ] } }`. Mettez une approbation (*Approvals and checks*) sur les environnements, les connexions de service et les groupes de variables sensibles.
  - GitHub Actions : limitez `on: push` à `main`. Rangez les secrets de déploiement dans un *environment* protégé, avec une règle qui n'accepte que `main`.
  - GitLab CI : une pipeline se lance sur toute branche poussée. Marquez les variables sensibles *Protected* : elles ne sont alors données qu'aux branches protégées.

**Une fois par poste**

- [ ] **Docker Desktop à jour**, et le réglage *Expose daemon on tcp://localhost:2375 without TLS* **désactivé**. `check.ps1` vérifie les deux.
- [ ] **Un profil de navigateur dédié** pour `*.localhost` et `localhost:<port>`, sans vos comptes connectés. Le front écrit par l'agent s'exécute dans votre navigateur Windows. Les adresses par nom séparent les cookies d'une boîte à l'autre ; ceux de `localhost:<port>` restent communs à tous les ports, donc à toutes les boîtes.

**À chaque session VS Code dans la boîte**

- [ ] **Pas d'agent SSH transmis.** VS Code transmet à la boîte l'agent SSH de Windows. Dans un terminal VS Code de la boîte :

  ```bash
  ssh-add -l
  ```

  La réponse attendue est `Could not open a connection to your authentication agent` ou `The agent has no identities`. Si des clés s'affichent, l'agent peut s'en servir avec tous vos droits : videz l'agent SSH de Windows (`ssh-add -D`), ou arrêtez le service *OpenSSH Authentication Agent*.
- [ ] **Pas de mot de passe dans le presse-papiers** pendant qu'un agent tourne : les extensions de la boîte peuvent le lire.

**Secrets dans la boîte**

Tout ce qui est dans la boîte peut en sortir par un domaine ouvert : jeton Git, jetons Claude et Copilot, user-secrets, jeton de flux de paquets, identifiants des services partagés. N'y mettez que des secrets **de dev**, aux droits minimaux, à expiration courte, et révocables.

**En cas de doute sur une boîte**

Une reconstruction ne suffit pas : le volume `<boîte>-home` garde `.bashrc`, `.npmrc`, `.vscode-server` et les connexions. Depuis le dossier de la boîte :

1. poussez ce qui doit l'être, puis `docker compose down` ;
2. `docker volume rm monprojet-home` ;
3. révoquez les jetons qui étaient dans la boîte (Git, Copilot, flux de paquets) et déconnectez Claude (voir « Claude Code ») ;
4. `docker compose up -d`, puis `check.ps1`. Les agents restent installés (ils sont dans l'image) : il faut seulement se reconnecter.

## Ouvrir un site à la boîte

1. Éditez `gateway\allowed-domains.txt` dans le dossier de la boîte. Retirez le `#` devant une ligne, ou ajoutez un domaine. Un point initial (`.exemple.com`) inclut les sous-domaines.
2. Depuis le dossier de la boîte, lancez :

   ```powershell
   docker compose up -d --build gateway
   ```

N'ouvrez que le nécessaire : chaque domaine ouvert est un endroit où un agent peut envoyer des données.

**Trouver le domaine qui manque.** Quand une commande échoue ou reste bloquée (restauration, appel d'API, extension), la passerelle note chaque refus. Depuis le dossier de la boîte :

```powershell
docker compose logs gateway | Select-String DENIED
```

Chaque ligne `TCP_DENIED/403 ... CONNECT domaine:443` donne un domaine refusé. Ouvrez seulement ceux dont vous avez besoin.

## Utiliser un flux de paquets privé

Cas d'un dépôt dont `nuget.config` ou `.npmrc` cite un flux privé, par exemple Azure Artifacts : `https://pkgs.dev.azure.com/<organisation>/...`. Il faut deux choses : ouvrir le domaine, puis donner un jeton à NuGet ou à npm.

### 1. Ouvrir le domaine

Dans `gateway\allowed-domains.txt`, puis `docker compose up -d --build gateway` (voir « Ouvrir un site à la boîte ») :

| Flux | Domaine |
|---|---|
| Azure Artifacts, adresse `pkgs.dev.azure.com` | retirer le `#` devant `pkgs.dev.azure.com` |
| Azure Artifacts, ancienne adresse `<organisation>.pkgs.visualstudio.com` | ajouter `<organisation>.pkgs.visualstudio.com` |
| Autre flux (Nexus, Artifactory…) | remplacer `#paquets.exemple.com` par son domaine |

Si la restauration échoue encore, regardez les refus de la passerelle : un flux peut renvoyer le téléchargement vers un domaine de stockage. N'ouvrez pas `.blob.core.windows.net` en entier, car il donne accès à tous les stockages Azure, pas seulement au vôtre.

### 2. Créer un jeton

Pour Azure DevOps : un PAT avec la seule permission **Packaging: Read**, limité à l'organisation, avec une expiration courte. Les agents de la boîte peuvent lire ce jeton. Il ne doit donc servir qu'à lire des paquets.

### 3. Donner le jeton à NuGet (.NET)

Dans un terminal de la boîte. `<NomDuFlux>` est le nom de la source dans le `nuget.config` du dépôt (attribut `key`), et `<url>` son adresse :

```bash
read -rs v && dotnet nuget add source "<url>" --name "<NomDuFlux>" \
  --username az --password "$v" --store-password-in-clear-text; unset v
dotnet restore
```

Le jeton est écrit dans `~/.nuget/NuGet/NuGet.Config`, dans le volume `home`, en dehors du dépôt. NuGet l'utilise pour la source du même nom. Sous Linux, NuGet ne sait pas chiffrer le mot de passe, d'où `--store-password-in-clear-text`. Pour changer de jeton : `dotnet nuget remove source "<NomDuFlux>"`, puis la même commande.

### 4. Donner le jeton à npm (Angular)

L'adresse du flux est dans le `.npmrc` du dépôt (ligne `registry=`). Remplacez-la ci-dessous, sans `https:`, avec la barre finale :

```bash
FEED=//pkgs.dev.azure.com/<organisation>/_packaging/<flux>/npm/registry/
read -rs v && b=$(printf %s "$v" | base64 -w0) && unset v
for p in "$FEED" "${FEED%registry/}"; do
  npm config set "$p:username" az
  npm config set "$p:_password" "$b"
  npm config set "$p:email" npm@exemple.com
done
unset b
npm ci
```

Le jeton est écrit, encodé en base64 (ce n'est pas un chiffrement), dans `~/.npmrc`, dans le volume `home`. Le `.npmrc` du dépôt n'est pas touché. L'adresse e-mail n'est pas utilisée, mais npm l'exige. Si le flux appartient à un projet, son adresse contient le projet : `//pkgs.dev.azure.com/<organisation>/<projet>/_packaging/<flux>/npm/registry/`.

Ne tapez jamais le jeton directement dans une commande : il finirait dans l'historique (`~/.bash_history`). C'est le rôle de `read -rs`.

## Contrôler l'isolation

Depuis le dossier de la boîte :

```powershell
powershell -ExecutionPolicy Bypass -File check.ps1
```

Ce que fait le script : il vérifie 22 points, vus de Windows et de l'intérieur de la boîte, plus un par service du dossier partagé si la boîte y est reliée, et un de plus si la boîte est dans un dépôt Git (`.env` ni suivi, ni pouvant l'être).

- aucun dossier Windows partagé ;
- aucun privilège ;
- réseau interne sans Internet ;
- ports limités à `127.0.0.1` ;
- Docker Desktop 4.44.3 ou plus récent, API Docker ni exposée sur `localhost:2375`, ni joignable depuis la boîte ou la passerelle ;
- compte SQL limité à sa base (« boîte sans base SQL » si SQL Server n'est pas relié) ;
- utilisateur ordinaire, sans `sudo` ni Docker ;
- pas d'accès direct à Internet, ni de résolution DNS externe ;
- Windows injoignable ;
- site non autorisé refusé ;
- NuGet et npm joignables ;
- chaque service partagé joignable s'il est relié à la boîte, injoignable sinon (liste lue dans `services\*\service.psd1` du dossier partagé). Les services HTTP (Keycloak, OpenBao, SonarQube) sont testés à travers le proxy de la boîte, ce qui vérifie aussi `NO_PROXY` ; OpenBao doit être descellé.

Le code de sortie vaut 0 si tout est conforme. À lancer après toute modification faite à la main.

Il vérifie aussi les réglages VS Code sur Windows. S'il en manque, il affiche un avertissement en jaune, sans le compter comme une erreur de la boîte.

## Supprimer une boîte

Irréversible : le code non poussé est perdu. Depuis le dossier de la boîte :

1. **Poussez le code** : dans la boîte, `git status` et `git log --branches --not --remotes` ne doivent rien montrer à garder.
2. **Si la boîte est reliée aux services partagés**, détachez-la d'abord, dans l'ordre donné par `shared\LISEZMOI.md` (réseau, puis comptes).
3. **Supprimez la boîte, ses volumes et ses images :**

   ```powershell
   powershell -ExecutionPolicy Bypass -File proxy.ps1 -Remove
   docker compose down --volumes --rmi local
   ```

4. Si la boîte était reliée : `docker network rm dev-monprojet`.
5. **Supprimez le dossier** de la boîte.

## Se connecter avec VS Code

C'est la façon prévue de travailler. La fenêtre VS Code reste sur Windows, mais l'éditeur de code, le terminal, la compilation, le débogage et les extensions de code tournent **dans la boîte**, grâce à l'extension Dev Containers.

### Régler VS Code, une fois par poste

Depuis le dossier de n'importe quelle boîte :

```powershell
powershell -ExecutionPolicy Bypass -File configure_vscode.ps1
```

| Paramètre | Rôle |
|---|---|
| `-Check` | Affiche l'état sans rien modifier. Le code de sortie vaut 1 s'il manque un réglage. |

Ce que fait le script : il ajoute ou corrige 8 réglages dans le `settings.json` du profil **Default** de VS Code (`%APPDATA%\Code\User`). Ces réglages :

- empêchent VS Code de **partager vos identifiants Git Windows** avec la boîte ;
- empêchent aussi le partage de votre configuration Git et de Docker, de votre connexion GitHub CLI et de vos services WSL ;
- coupent l'ouverture automatique de ports ;
- font télécharger les extensions par Windows, puis les copient dans la boîte. La boîte n'a donc pas besoin d'accéder à la boutique d'extensions.

Les règles d'écriture :

- **Vos autres réglages et vos commentaires sont gardés.** Les lignes ajoutées reprennent l'indentation du fichier.
- **Une copie datée** (`settings.json.bak-…`) est faite avant toute écriture.
- **Le résultat est relu.** En cas d'écart, l'ancien fichier est remis.
- **Une clé présente deux fois, ou partageant sa ligne avec une autre, est refusée** : le script demande de la corriger à la main.
- **Relancé, il ne change rien** si tout est déjà en place.

La liste des réglages est dans `vscode\settings-windows.json` du dossier de la boîte. Pour VS Code Insiders, définissez d'abord `$env:DEVINFRA_VSCODE_USER = "$env:APPDATA\Code - Insiders\User"`.

### Extensions de la boîte

```powershell
powershell -ExecutionPolicy Bypass -File configure_plugins_vscode.ps1
```

`create_box.ps1` et `agents.ps1` lancent ce script eux-mêmes, depuis le dossier de la boîte. Il sert seulement à remettre la configuration en place.

Ce que fait le script : il écrit la configuration d'attache de Dev Containers pour l'image `monprojet-dev:local`, dans le dossier `globalStorage\ms-vscode-remote.remote-containers\imageConfigs` de VS Code. À la connexion, VS Code ouvre alors `/workspace` et installe **dans la boîte** :

- `ms-dotnettools.csharp` (C#) ;
- `angular.ng-template` (Angular Language Service) ;
- `anthropic.claude-code`, seulement si l'agent Claude est installé dans la boîte.

Le script règle aussi la boîte avec `git.terminalAuthentication` à `false` : Git demande ses jetons dans le terminal plutôt que dans une barre de VS Code. Pour une fenêtre déjà connectée, fermez-la et reconnectez-vous.

Les extensions et les réglages que vous ajoutez à ce fichier sont gardés. Une extension déjà installée n'est jamais désinstallée.

C# Dev Kit n'est pas installé d'office : sa licence passe par un compte Microsoft (Visual Studio), à connecter dans VS Code, et cette connexion peut être transmise à la boîte. Si vous en avez besoin, ajoutez-le dans la boîte avec **Install in Container**.

### Se connecter

1. Vérifiez que la boîte tourne : Docker Desktop lancé, conteneur `monprojet-dev-dev-1` démarré.
2. `Ctrl+Shift+P` › **Dev Containers: Attach to Running Container** › `monprojet-dev-dev-1`.
3. VS Code ouvre `/workspace`. Ouvrez le dossier du dépôt une fois cloné (**File › Open Folder**).

En bas à gauche, VS Code affiche alors `Container monprojet-dev-dev-1`. Dans la vue Extensions, les extensions de code doivent apparaître sous « Container … - Installed », jamais sous « Local ». Une extension ajoutée à la main se met toujours avec **Install in Container**.

**Lancement.** Copiez `vscode\launch.json` et `tasks.json` dans le `.vscode\` du dépôt. **F5** › « API + Angular » lance l'API et l'interface dans la boîte, sur les bons ports. Ouvrez ensuite `http://monprojet.localhost` dans votre navigateur Windows. Si rien ne répond, voir « Lancer l'application ».

Vous pouvez ouvrir plusieurs fenêtres VS Code sur la même boîte. Chacune peut avoir sa propre session Claude Code.

**Limites :**

| Limite | Explication |
|---|---|
| **La fenêtre VS Code est sur Windows** | Les extensions d'interface (thèmes, raccourcis) et le presse-papiers sont sur Windows. Une extension installée en *Local* travaille sur Windows, pas dans la boîte. |
| **Connexions transmises par VS Code** | Si vous vous connectez à un compte dans VS Code, par exemple GitHub pour Copilot Chat, VS Code peut transmettre ce jeton aux extensions de la boîte. N'y connectez que des comptes aux droits limités. |
| **Sites des extensions** | Une extension qui appelle un service (Copilot, Claude, SonarQube…) passe par la passerelle. Il faut ouvrir son domaine (voir « Ouvrir un site à la boîte »). Sinon, elle échoue sans toujours dire pourquoi. |
| **Fichiers du dépôt écrits par un agent** | Un agent peut modifier `.vscode/tasks.json` ou `launch.json`. Ces tâches s'exécutent dans la boîte, pas sur Windows, mais relisez-les avant de lancer F5 ou une tâche. Gardez la confiance de l'espace de travail (*Workspace Trust*) activée. |
| **Ports** | Seuls l'interface (4200) et l'API (5075) arrivent jusqu'à Windows, par la passerelle. Un autre port de la boîte demande un transfert manuel (vue *Ports*), qui reste limité à votre poste. |
| **Reconstruction** | `agents.ps1` et `docker compose up -d --build` recréent la boîte. VS Code se déconnecte et demande de recharger la fenêtre. Le code et les extensions sont gardés dans les volumes. |
| **Le code n'est pas sur Windows** | Il est dans le volume `<boîte>-code`. On le récupère par Git (push) ou par `docker compose cp`. Pas d'explorateur Windows ni d'outil Windows directement sur les fichiers. |

## Se connecter avec Visual Studio

Visual Studio (Windows) **ne sait pas travailler dans la boîte**. Il n'a pas d'équivalent de Dev Containers : il ouvre des solutions situées sur Windows, et compile et exécute sur Windows. Ses outils conteneurs (*Container Tools*) font l'inverse : ils construisent un conteneur à partir d'un code qui est sur Windows, et y montent ce code.

Ce qui fonctionne sans casser l'isolation :

| Usage | Comment |
|---|---|
| **Base de données** | *Affichage › Explorateur d'objets SQL Server* › *Ajouter SQL Server* : serveur `127.0.0.1,<SQL_PORT>` des services partagés, authentification SQL Server, puis cocher *Faire confiance au certificat du serveur*. Utilisez le compte `<boîte>_app` (mot de passe : `APP_SQL_PASSWORD` du `.env` de la boîte) plutôt que `sa`. |
| **Appeler l'API** | Un fichier `.http`, ou le navigateur, sur `http://api.<boîte>.localhost`, qui passe par la passerelle. |
| **Relire le code** | Sur le site du dépôt (pull request GitHub ou Azure DevOps), pas dans Visual Studio : voir ci-dessous. |

À éviter, parce que cela casse l'isolation :

- **Ouvrir dans Visual Studio sur Windows le code écrit dans la boîte**, que ce soit un clone ou le volume lu à travers `\\wsl.localhost\docker-desktop…`. Il suffit d'ouvrir la solution : Visual Studio lance aussitôt la restauration NuGet et une compilation en arrière-plan. Celles-ci exécutent les cibles MSBuild du dépôt, puis la compilation, les tests et les scripts `npm` (`postinstall`) font de même, sur Windows et avec vos droits. Un agent pourrait y avoir glissé du code, et ce code s'exécuterait hors de la boîte.
- **Activer *Container Tools* ou *Docker Compose* de Visual Studio sur ce code.** Ils montent un dossier Windows dans un conteneur, et ce conteneur n'est ni la boîte ni derrière sa passerelle.

**Déboguer la boîte depuis Visual Studio** (*Déboguer › Attacher au processus*, type de connexion *Docker (Linux Container)*) est possible en théorie, mais **non testé ici**. Le débogueur doit être installé dans la boîte, alors qu'elle n'accède pas à Internet. Les sources ne sont pas sur Windows, ce qui empêche le pas à pas. Et la boîte n'a aucun privilège système. Pour déboguer, utilisez VS Code.

En résumé : VS Code pour écrire, compiler et déboguer dans la boîte ; Visual Studio seulement pour la base de données et les appels d'API ; la relecture du code sur le site du dépôt.

---

## Aide-mémoire Docker Compose

Chaque commande se lance **dans le dossier indiqué** : celui de la boîte, ou `shared` pour les services partagés.

**État et journaux**

| Commande | Effet |
|---|---|
| `docker compose ps` | Conteneurs du dossier et leur état |
| `docker compose logs -f` | Journaux en continu (`Ctrl+C` pour quitter) |
| `docker compose logs sql` | Journaux de SQL Server (dans `shared` ; de même `postgres`, `keycloak`, `openbao`, `sonarqube`) |
| `docker compose logs gateway` | Journaux de la passerelle : sites acceptés ou refusés |
| `docker ps -a` | Tous les conteneurs du poste |

**Démarrer et arrêter**

| Commande | Effet |
|---|---|
| `docker compose up -d` | Démarre, ou recrée ce qui a changé |
| `docker compose up -d --build` | Reconstruit les images puis démarre (après un changement de Dockerfile ou de versions) |
| `docker compose up -d --build gateway` | Reconstruit la passerelle seule (après un changement de `allowed-domains.txt`) |
| `docker compose stop` | Arrête sans rien supprimer |
| `docker compose start` | Redémarre ce qui a été arrêté |
| `docker compose restart dev` | Redémarre la boîte |

Après un redémarrage du PC, tout repart seul (`restart: unless-stopped`) dès que Docker Desktop est lancé, sauf OpenBao qui reste scellé : lancez `unseal.ps1` depuis `shared`. Un conteneur arrêté à la main avec `stop` reste arrêté.

**Entrer dans une boîte**

| Commande | Effet |
|---|---|
| `docker compose exec dev bash` | Terminal dans la boîte, en utilisateur `dev` |
| `docker compose exec dev claude` | Lance Claude Code directement |
| `docker compose cp fichier dev:/workspace/` | Copie un fichier de Windows vers la boîte |
| `docker compose cp dev:/workspace/fichier .` | Copie un fichier de la boîte vers Windows |

**Vérifier et nettoyer**

| Commande | Effet |
|---|---|
| `docker compose config` | Affiche la configuration finale. Elle contient les secrets : ne la partagez pas |
| `docker compose config --quiet` | Vérifie seulement que la configuration est valide |
| `docker volume ls` | Volumes : `<boîte>-code`, `<boîte>-home`, `shared-<service>-data` |
| `docker network ls --filter name=dev-` | Réseaux des boîtes reliées. Docker Desktop n'affiche pas les réseaux : seule la ligne de commande les montre |
| `docker system df` | Place prise par Docker |
| `docker builder prune` | Vide le cache de construction (sans toucher aux volumes) |

**À ne pas faire**

- `docker compose down -v` : supprime les volumes, donc le code ou les bases. Pour supprimer une boîte, voir « Supprimer une boîte ».
- Ajouter dans un `compose.yaml` un dossier Windows (`C:\...:/...`), `docker.sock`, `privileged: true` ou un port sans `127.0.0.1:`. Cela casserait l'isolation, et `check.ps1` le signalerait.
