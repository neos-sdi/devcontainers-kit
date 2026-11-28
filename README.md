# dev-infra v2 : boîtes de développement isolées

## Introduction

Ce kit sert à développer une application .NET et Angular dans une **boîte Docker isolée**. Des agents de code comme Claude Code ou GitHub Copilot peuvent y travailler sans risque pour le poste Windows.

Dans la boîte, un agent :

- **ne voit pas vos fichiers Windows**, car aucun dossier du PC n'y est monté ;
- **ne sort sur Internet que vers une liste de sites autorisés** : paquets NuGet et npm, documentation, et les services de l'agent ;
- **n'accède qu'à sa propre base SQL**, avec un compte limité à cette base ;
- **n'a pas les droits d'administrateur** : utilisateur ordinaire, sans `sudo` ni accès à Docker.

Le code vit dans un volume Docker, propre à chaque projet. Vous le clonez à la main dans la boîte, puis vous le modifiez depuis VS Code, qui s'attache à la boîte.

**Prérequis** :

- Windows 10 ou 11 ;
- Docker Desktop en mode conteneurs Linux (WSL 2) ;
- VS Code avec l'extension **Dev Containers** ;
- Windows PowerShell 5.1, livré avec Windows.

## Comment ça marche

Il y a deux sortes de conteneurs :

- **un conteneur transverse SQL Server**, partagé par tous les projets ;
- **par projet, une boîte applicative et sa passerelle.**

```
 Windows (votre poste)
 │
 │  127.0.0.1 seulement : rien n'est ouvert au réseau local
 │
 ├── navigateur ──► 127.0.0.1:4200 / 5075 ─────────┐
 ├── SSMS ────────► 127.0.0.1:14333 ──────┐        │
 └── VS Code ─────► (Dev Containers)      │        │
                                          │        │
 ┌─────────────── Docker ────────────────────────────────────────────────────┐
 │                                        │        │                         │
 │   ┌─ transverse ──────────┐            │        │                         │
 │   │  SQL Server           │◄───────────┘        │                         │
 │   │  base alpha  (alpha_app)                    │                         │
 │   │  base beta   (beta_app)                     │                         │
 │   └───┬──────────────┬────┘                     │                         │
 │       │ dev-alpha    │ dev-beta   (réseaux internes, sans Internet)       │
 │       │              │                          │                         │
 │   ┌───┴─ alpha ──────┼─────────────────┐        │                         │
 │   │  boîte (dev)     │      passerelle ◄────────┘                         │
 │   │  code, agents ───┼────► (Squid) ─────────────► Internet               │
 │   │  volumes alpha-code, alpha-home    │       liste de sites autorisés   │
 │   └──────────────────┼─────────────────┘                                  │
 │                  ┌───┴─ beta ─── (même chose) ─┐                          │
 │                  └─────────────────────────────┘                          │
 └───────────────────────────────────────────────────────────────────────────┘
```

Les cloisonnements :

| Frontière | Ce qui l'assure |
|---|---|
| **Boîte ↔ fichiers Windows** | Aucun dossier Windows monté. Le code est dans le volume `<projet>-code`. |
| **Boîte ↔ Internet** | La boîte est sur un réseau interne, sans route vers Internet. Elle sort par sa passerelle, qui n'accepte que les domaines de `gateway\allowed-domains.txt`, en HTTPS. |
| **Boîte ↔ Windows et réseau local** | La passerelle refuse les adresses privées. `host.docker.internal` est injoignable. |
| **Boîte ↔ autres boîtes** | Chaque projet a son réseau interne (`dev-<projet>`). Les boîtes ne se voient pas. |
| **Boîte ↔ SQL** | La boîte ne joint SQL que par son réseau interne, avec le compte `<base>_app`. Ce compte est propriétaire de sa base seulement, n'est pas administrateur et ne peut ni lire ni supprimer les autres bases. |
| **Boîte ↔ système** | Utilisateur `dev` sans `sudo`, aucun privilège Linux (`cap_drop: ALL`, `no-new-privileges`), pas d'accès à Docker. |
| **Ports ↔ réseau local** | Les ports SQL, interface et API sont publiés sur `127.0.0.1` seulement. |
| **Secrets** | Les mots de passe du kit sont générés au hasard, rangés dans des fichiers `.env`, jamais affichés ni passés dans une ligne de commande. Ceux de l'application sont dans les user-secrets de la boîte (voir « Gérer les secrets de l'application »). |

`check.ps1` contrôle ces frontières, en 23 points. Les scripts le lancent eux-mêmes à la fin de chaque changement.

### Dossiers

```
dev-infra\                     créé par init.ps1
  create_db.ps1  create_app_container.ps1  agents.ps1
  check.ps1  backup_db.ps1  remove_project.ps1
  configure_vscode.ps1  configure_plugins_vscode.ps1
  .gitignore                   pour versionner dev-infra sans ses secrets (voir ci-dessous)
  lib\                         fonctions communes
  templates\app\               modèle de boîte (Dockerfile, compose, passerelle, agents, vscode)
  transverse\                  SQL Server
    .env                       mot de passe sa (secret)
    databases\<base>.env       compte de chaque base (secret)
    networks\<projet>.yaml     réseau interne de chaque projet
  backups\                     sauvegardes .bak
  <projet>\                    une boîte par projet
    .env                       ports, base, jetons (secret)
    gateway\allowed-domains.txt
    vscode\
```

`dev-infra` contient des secrets. Ne le mettez dans Git qu'avec le `.gitignore` écrit par `init.ps1` (voir « Versionner dev-infra »).

### Versionner dev-infra

Les fichiers propres à chaque projet méritent d'être versionnés : surtout `gateway\allowed-domains.txt`, et vos ajouts au `compose.yaml` ou au `Dockerfile`. Cela permet de voir ce qui a été ouvert à une boîte, et quand.

`init.ps1` écrit dans `dev-infra` un `.gitignore` en **liste d'autorisations**. Tout y est ignoré, sauf, dans chaque `<projet>\` :

- `compose.yaml` et `Dockerfile` ;
- `agents\*.yaml` ;
- `gateway\` : `allowed-domains.txt`, `squid.conf` et `Dockerfile` ;
- `vscode\*.json`.

Les `.env` et les `.bak` restent donc hors de Git, comme tout nouveau fichier. Les scripts, `templates\` et `transverse\` sont des copies du kit : ils sont versionnés dans le dépôt du kit, pas ici.

Après `init.ps1`, depuis `dev-infra` :

```powershell
git init
```

```powershell
git add .
```

```powershell
git status
```

`git status` ne doit lister que des fichiers de la liste ci-dessus. Faites ensuite le premier commit.

Les règles :

- **Un dépôt privé seulement.** `allowed-domains.txt` peut révéler des noms internes (GitHub Enterprise, SonarQube, flux de paquets).
- **Jamais cloné dans une boîte.** Un agent ne doit pas pouvoir proposer de changement à ses propres barrières.
- **Jamais de `git add -f`** sur un fichier ignoré.
- **Pour versionner un autre fichier**, ajoutez une ligne `!/*/chemin` au `.gitignore`. `init.ps1` ne remplace jamais ce fichier.

Les contrôles :

- `init.ps1` et `backup_db.ps1` acceptent un dépôt Git, mais seulement s'il **ignore** les `.env` et les `.bak`. Sinon, ils s'arrêtent avant d'écrire.
- `check.ps1` ajoute alors un point : aucun secret ne doit être suivi par Git, ni pouvoir l'être. Un `.env` ajouté avec `git add -f` est signalé.
- Un dossier `dev-infra` placé dans un autre dépôt, qui n'ignore pas ces fichiers, reste refusé.

### Lancer un script

Tous les scripts se lancent depuis une fenêtre PowerShell, ainsi :

```powershell
powershell -ExecutionPolicy Bypass -File <script>.ps1 <paramètres>
```

Chaque script :

- vérifie avant d'agir ;
- s'arrête à la première erreur ;
- peut être relancé après une correction.

---

## Créer le serveur de base de données

À faire une fois par poste, **depuis le dossier du kit décompressé** :

```powershell
powershell -ExecutionPolicy Bypass -File init.ps1 -Path C:\dev\dev-infra
```

| Paramètre | Par défaut | Rôle |
|---|---|---|
| `-Path` | `%USERPROFILE%\dev-infra` | Dossier à créer. Il doit être vide ou nouveau, et hors de tout dépôt Git qui n'ignorerait pas ses secrets (voir « Versionner dev-infra »). |
| `-InfraName` | `transverse` | Préfixe des noms Docker du SQL : conteneur, volume `<nom>-sql-data`, réseau. |
| `-SqlPort` | premier libre à partir de 14333 | Port SQL sur Windows (`127.0.0.1`). |

Ce que fait le script :

1. **Vérifie les prérequis** : Docker en conteneurs Linux, un dossier hors de Git (ou dans un dépôt qui ignore ses secrets), des noms Docker et un port libres.
2. **Copie le kit** dans le dossier : scripts, modèles et `transverse`.
3. **Génère le mot de passe `sa`** dans `transverse\.env`. Il n'est jamais affiché.
4. **Démarre SQL Server 2022 Developer** et attend qu'il soit prêt. La première fois, le téléchargement prend quelques minutes.
5. **Contrôle** qu'une vraie requête répond, que le port est limité à `127.0.0.1` et que SQL est joignable depuis Windows.

Pour vous connecter avec SSMS ou Azure Data Studio :

- **serveur** `127.0.0.1,<port>` ;
- **compte** `sa`, avec le mot de passe de `transverse\.env` ;
- **certificat** : cocher « Faire confiance au certificat du serveur ».

Relancé, le script garde le mot de passe et les données. Il remet à jour les scripts dans `dev-infra`.

> Les scripts suivants se lancent **depuis le dossier `dev-infra`**.

## Ajouter une base de données

```powershell
powershell -ExecutionPolicy Bypass -File create_db.ps1 -Name monprojet
```

| Paramètre | Rôle |
|---|---|
| `-Name` | Nom de la base : 2 à 30 minuscules ou chiffres, en commençant par une lettre. Le compte s'appellera `<nom>_app`. |

Ce que fait le script :

1. **Démarre SQL Server** s'il est arrêté.
2. **Crée la base et son compte `monprojet_app`.** Le mot de passe est aléatoire et rangé dans `transverse\databases\monprojet.env`.
3. **Se connecte avec ce compte** et vérifie qu'il arrive sur sa base, qu'il en est propriétaire et qu'il n'est pas administrateur.
4. **Vérifie le cloisonnement** : aucune autre base de projet ne lui est accessible.

Les droits du compte :

- il est **propriétaire de sa base**, ce qui suffit pour les migrations Entity Framework ;
- il **peut créer des bases de tests**.

Il ne peut ni lire ni supprimer les bases des autres projets.

Un nom déjà pris par une base qui n'a pas été créée par ce kit est refusé.

## Ajouter une application

À lancer après « Ajouter une base de données ». Sans base créée par `create_db.ps1`, la boîte est créée **sans base SQL** : SQL Server n'est pas relié à son réseau et la chaîne de connexion reste vide.

```powershell
powershell -ExecutionPolicy Bypass -File create_app_container.ps1 -Name monprojet -Git github
```

| Paramètre | Par défaut | Rôle |
|---|---|---|
| `-Name` | (obligatoire) | Nom du projet : dossier `dev-infra\<nom>`, conteneurs, volumes. |
| `-Database` | le nom du projet | Base créée par `create_db.ps1`. Une base ne sert qu'à une boîte. Absente : boîte sans base. |
| `-Git` | `none` | Domaine Git à ouvrir pour cloner : `github` (github.com), `azure` (dev.azure.com) ou `none`. |
| `-UiPort` | premier libre à partir de 4200 | Port de l'interface Angular sur Windows. |
| `-ApiPort` | premier libre à partir de 5075 | Port de l'API sur Windows. |
| `-ApiProject` | `MonProjet.Api` | Dossier et nom du projet API, pour `vscode\launch.json`. |
| `-UiFolder` | `mon-ui` | Dossier Angular, pour `vscode\launch.json`. |

Ce que fait le script :

1. **Vérifie** que les noms Docker sont libres et que les ports sont disponibles. Si la base n'a pas de fichier `transverse\databases\<base>.env`, annonce une boîte sans base.
2. **Crée `dev-infra\monprojet`** à partir du modèle. Le `.env` y reçoit les ports et le compte SQL de la base (vide sans base).
3. **Crée le réseau interne `dev-monprojet`** et y relie SQL Server, qui est coupé quelques secondes. Sans base, le réseau est créé sans SQL Server.
4. **Construit et démarre la boîte et sa passerelle.** La première fois, cela prend plusieurs minutes.
5. **Contrôle l'isolation** (23 points).
6. **Prépare la connexion VS Code** avec `configure_plugins_vscode.ps1`, puis affiche les adresses.

La boîte contient :

- .NET 10 SDK et `dotnet-ef` ;
- Node 24 et npm ;
- Chromium pour Playwright ;
- Git, GitHub CLI et Azure CLI.

Dans la boîte, l'application lit sa base dans la variable `ConnectionStrings__DefaultConnection`, déjà renseignée.

Pour travailler dans la boîte, voir « Se connecter avec VS Code ».

## Rattacher le container de dev à un container transverse

Pour une boîte créée sans base, quand la base est créée ensuite. Le kit crée la base ; le rattachement se fait à la main, depuis `dev-infra` (exemple avec `monprojet`).

1. **Créer la base :**

   ```powershell
   powershell -ExecutionPolicy Bypass -File create_db.ps1 -Name monprojet
   ```

2. **Renseigner la base dans `monprojet\.env`**, avec les valeurs de `transverse\databases\monprojet.env` :

   ```
   DB_NAME=monprojet
   DB_LOGIN=monprojet_app
   APP_SQL_PASSWORD='<DB_PASSWORD de transverse\databases\monprojet.env>'
   ```

3. **Brancher SQL Server sur le réseau de la boîte**, sous le nom `sql` attendu par la chaîne de connexion (depuis `transverse`) :

   ```powershell
   docker network connect --alias sql dev-monprojet (docker compose ps -q sql)
   ```

4. **Redémarrer la boîte** pour qu'elle relise son `.env` (depuis `monprojet`) :

   ```powershell
   docker compose up -d
   ```

5. **Contrôler** : `check.ps1 -Name monprojet` vérifie alors les droits du compte SQL et que SQL Server est joignable.

À savoir :

- **Le branchement tient aux redémarrages, pas à une recréation du conteneur SQL** (changement de `transverse\.env`, nouvelle image, `create_app_container.ps1` d'un autre projet). Refaites alors l'étape 3.
- **N'ajoutez pas `transverse\networks\monprojet.yaml`** : le réseau `dev-monprojet` a été créé hors du compose transverse, qui refuserait de le reprendre.
- `remove_project.ps1` lit `DB_NAME` dans le `.env` : la base est supprimée avec la boîte, sauf avec `-KeepDatabase`.

## Cloner le dépôt

Le domaine Git doit être ouvert : `-Git github` ou `-Git azure` à la création, sinon voir « Ouvrir un site à la boîte ».

Dans un terminal de la boîte (VS Code, ou `docker compose exec dev bash` depuis `dev-infra\monprojet`) :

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
| Azure DevOps | n'importe quel texte | jeton (PAT) *Code: Read & write*, limité à l'organisation, expiration courte |

Ne donnez jamais votre vrai mot de passe. Un jeton Azure DevOps ouvre tous les dépôts de l'organisation.

La question est posée dans le terminal : le kit règle la boîte avec `git.terminalAuthentication` à `false`. Sans ce réglage, VS Code pose la question dans une petite barre en haut de sa fenêtre, facile à manquer, et le clone semble bloqué sur `Cloning into...`. Si c'est le cas, faites Ctrl+C puis relancez avec `GIT_ASKPASS= git clone ...`.

Le jeton est enregistré dans `/home/dev/.git-credentials`, dans le volume `<projet>-home`. Il reste après un redémarrage ou une reconstruction, et ne se retape qu'à son expiration.

Protégez `main` côté serveur, pour qu'un agent ne puisse pas y pousser directement :

- sur GitHub, avec une règle de protection de branche ;
- sur Azure DevOps, avec une stratégie de branche.

Ensuite : « Gérer les secrets de l'application », puis « Lancer l'application sur les bons ports ».

## Gérer les secrets de l'application

En dev, une API .NET lit ses secrets (clés d'API, mots de passe de services, identifiants d'application) dans les **user-secrets**, un fichier JSON rangé en dehors du dépôt :

| | Emplacement |
|---|---|
| Windows (Visual Studio) | `%APPDATA%\Microsoft\UserSecrets\<UserSecretsId>\secrets.json` |
| Boîte | `/home/dev/.microsoft/usersecrets/<UserSecretsId>/secrets.json` |

`<UserSecretsId>` est dans le `.csproj` de l'API (balise `<UserSecretsId>`). Le `.csproj` est versionné, donc l'identifiant est le même sur Windows et dans la boîte. Dans la boîte, le fichier est dans le volume `<projet>-home` : il reste après un redémarrage ou une reconstruction, et il n'est jamais commité.

### Recopier les secrets de Visual Studio

Si les secrets existent déjà sur Windows, envoyez-les d'un coup dans la boîte. Dans PowerShell sur Windows, depuis `dev-infra\monprojet` :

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
- **La chaîne de connexion SQL est déjà fournie.** La boîte reçoit `ConnectionStrings__DefaultConnection` (base et compte du projet) en variable d'environnement. Elle passe avant les user-secrets : inutile de la mettre dans les user-secrets.
- **Un secret qui sert à appeler un service externe** (Key Vault, Graph, une API) ne suffit pas : ouvrez aussi le domaine du service (voir « Ouvrir un site à la boîte »).
- **Pas de secret dans le front Angular.** Tout ce qui est dans le bundle est visible dans le navigateur. Faites passer l'appel par l'API.
- **Les autres jetons** ont leur place ailleurs : jeton Git, voir « Cloner le dépôt » ; jeton de flux de paquets, voir « Utiliser un flux de paquets privé » ; jeton Copilot, dans le `.env` du projet via `agents.ps1`.

## Lancer l'application sur les bons ports

Depuis Windows, on n'atteint la boîte que par deux ports, publiés sur `127.0.0.1` par la passerelle. Leurs numéros sont dans `dev-infra\monprojet\.env` :

| Variable | Pour | Adresse dans le navigateur Windows |
|---|---|---|
| `UI_PORT` | l'interface Angular | `http://localhost:<UI_PORT>` |
| `API_PORT` | l'API .NET | `http://localhost:<API_PORT>` |

```
 navigateur ──► 127.0.0.1:UI_PORT ──► passerelle ──► dev:UI_PORT  (ng serve)
            ──► 127.0.0.1:API_PORT ─► passerelle ──► dev:API_PORT (dotnet run)
```

La passerelle est un autre conteneur. Elle transmet au **même numéro de port** dans la boîte. Une application n'est donc visible depuis Windows que si elle respecte **deux règles** :

1. **le port** est exactement `UI_PORT` ou `API_PORT` ;
2. **l'adresse d'écoute** est `0.0.0.0`. Avec `localhost`, la valeur par défaut d'Angular et de .NET, elle n'accepte que les connexions venues de la boîte elle-même, et la passerelle est refusée.

### Commandes

Dans un terminal de la boîte, en remplaçant les ports par ceux du `.env` :

```bash
# Interface Angular
cd /workspace/<depot>/<dossier-ui>
npx ng serve --host 0.0.0.0 --port 4200

# API .NET (autre terminal)
cd /workspace/<depot>/<ProjetApi>
dotnet run --urls http://0.0.0.0:5075
```

Avec VS Code, la configuration F5 « API + Angular » du kit passe déjà ces options. Copiez `dev-infra\monprojet\vscode\launch.json` et `tasks.json` dans le `.vscode\` du dépôt. Les ports y sont remplis à la création de la boîte. Vérifiez les noms de dossier et de projet.

Évitez d'écrire `0.0.0.0` et ces ports dans `angular.json` ou `launchSettings.json` : ces fichiers sont versionnés, et le réglage s'appliquerait aussi aux collègues qui travaillent hors boîte. Passez-les en ligne de commande ou par F5.

### Le front qui appelle l'API

Le navigateur tourne sur Windows. L'adresse de l'API vue par le front est donc `http://localhost:<API_PORT>`, en **http** : la passerelle ne transmet pas les ports HTTPS de .NET (7xxx).

- **Le plus simple** : un proxy Angular. Le navigateur ne parle qu'à `UI_PORT`, et `ng serve` relaie les appels vers l'API, dans la boîte. Il n'y a pas de règle CORS à prévoir. Dans `proxy.conf.json` : `"/api": { "target": "http://localhost:5075" }`.
- **Sinon**, si le front appelle l'API en direct (`environment.ts`) : mettez `http://localhost:<API_PORT>` et autorisez l'origine `http://localhost:<UI_PORT>` dans la politique CORS de l'API.

### Ça ne répond pas ?

Vérifiez depuis un terminal de la boîte, en passant par le nom réseau de la boîte (`dev`), comme la passerelle :

```bash
curl --noproxy '*' -sS -o /dev/null -w '%{http_code}\n' http://dev:4200
```

| Résultat | Signification |
|---|---|
| Un code HTTP (200, 403, 404, 500…) | L'application écoute au bon endroit. Le problème est ailleurs : URL, front, CORS. |
| `Connection refused` | Rien n'écoute sur ce port avec `0.0.0.0`. Vérifiez le port et `--host 0.0.0.0` / `--urls http://0.0.0.0:...`. |

Pour voir sur quels ports l'application écoute vraiment, regardez son message de démarrage : `Local: http://localhost:4200/` pour Angular, `Now listening on: http://...` pour .NET. Si on y lit `localhost` ou un autre port que ceux du `.env`, c'est la cause.

Pour changer `UI_PORT` ou `API_PORT` : modifiez `.env`, puis `docker compose up -d` depuis `dev-infra\monprojet`. Seule la passerelle est recréée. Le nouveau port doit être libre sur Windows. Reportez-le aussi dans le `launch.json` du dépôt.

## Ajouter ou retirer un agent de code

```powershell
powershell -ExecutionPolicy Bypass -File agents.ps1 -Name monprojet -Agents claude
```

| Paramètre | Rôle |
|---|---|
| `-Name` | Projet (la boîte doit tourner). |
| `-Agents` | `claude`, `copilot`, `both` ou `none`. La valeur donne l'état voulu : un agent absent de la liste est retiré. |

Ce que fait le script :

1. **Contrôle la boîte** avant tout changement.
2. **Ouvre les domaines de l'agent** dans la passerelle et ferme ceux des agents retirés. Pour Copilot, il demande le jeton s'il manque, en saisie masquée : un jeton *fine-grained* à votre nom, avec la seule permission **Copilot Requests**.
3. **Reconstruit la boîte.** Le code et les connexions sont gardés ; les programmes en cours sont arrêtés.
4. **Vérifie que chaque agent est présent ou absent**, selon la demande.
5. **Contrôle l'isolation**, puis met à jour les extensions VS Code de la boîte : l'extension Claude Code est ajoutée ou retirée avec l'agent.

Avant la première session d'un agent, voir « Avant de confier une boîte à un agent ».

Utilisation :

- **Claude** : dans VS Code, avec l'extension installée dans la boîte, ou en tapant `claude` dans un terminal. La connexion se fait la première fois et reste dans le volume `home`.
- **Copilot** : taper `copilot` dans un terminal de la boîte.

## Avant de confier une boîte à un agent

Dans sa boîte, l'agent peut tout faire : c'est voulu. Les vrais risques sont ailleurs : ce qu'il peut casser ou emporter **en dehors** de la boîte, par erreur ou parce qu'il a lu une instruction piégée (README, issue, paquet). Ces réglages se font une fois et ne gênent pas le travail.

**Une fois par dépôt**

- [ ] **Protéger `main`** : pas de push direct, pas de force-push, pas de suppression. Sur GitHub, avec une règle de protection de branche (ou un *ruleset*). Sur Azure DevOps, avec une stratégie de branche. Les autres branches peuvent rester libres.
- [ ] **Jeton Git minimal** : limité à ce dépôt, *Contents: Read and write*, expiration courte. Sur GitHub, **jamais la permission *Workflows*** : sans elle, l'agent ne peut pas pousser une modification de `.github/workflows`.
- [ ] **CI sans secrets sur les branches de l'agent.** Une branche poussée par l'agent peut lancer le pipeline, donc son code, avec les secrets du pipeline.
  - Azure Pipelines : un YAML **sans `trigger:` se déclenche sur toutes les branches**. Écrivez `trigger: { branches: { include: [ main ] } }`. Mettez une approbation (*Approvals and checks*) sur les environnements, les connexions de service et les groupes de variables sensibles.
  - GitHub Actions : limitez `on: push` à `main`. Rangez les secrets de déploiement dans un *environment* protégé, avec une règle qui n'accepte que `main`.

**Une fois par poste**

- [ ] **Docker Desktop à jour**, et le réglage *Expose daemon on tcp://localhost:2375 without TLS* **désactivé**. `check.ps1` vérifie les deux.
- [ ] **Un profil de navigateur dédié** pour `localhost:<UiPort>` et `localhost:<ApiPort>`, sans vos comptes connectés. Le front écrit par l'agent s'exécute dans votre navigateur Windows. De plus, les cookies de `localhost` sont communs à tous les ports, donc à toutes les boîtes.

**À chaque session VS Code dans la boîte**

- [ ] **Pas d'agent SSH transmis.** VS Code transmet à la boîte l'agent SSH de Windows. Dans un terminal VS Code de la boîte :

  ```bash
  ssh-add -l
  ```

  La réponse attendue est `Could not open a connection to your authentication agent` ou `The agent has no identities`. Si des clés s'affichent, l'agent peut s'en servir avec tous vos droits : videz l'agent SSH de Windows (`ssh-add -D`), ou arrêtez le service *OpenSSH Authentication Agent*.
- [ ] **Pas de mot de passe dans le presse-papiers** pendant qu'un agent tourne : les extensions de la boîte peuvent le lire.

**Secrets dans la boîte**

Tout ce qui est dans la boîte peut en sortir par un domaine ouvert : jeton Git, jetons Claude et Copilot, user-secrets, jeton de flux de paquets. N'y mettez que des secrets **de dev**, aux droits minimaux, à expiration courte, et révocables.

**En cas de doute sur une boîte**

Une reconstruction ne suffit pas : le volume `<projet>-home` garde `.bashrc`, `.npmrc`, `.vscode-server` et les connexions. Depuis `dev-infra\monprojet` :

1. poussez ce qui doit l'être, puis `docker compose down` ;
2. `docker volume rm monprojet-home` ;
3. révoquez les jetons qui étaient dans la boîte (Git, Copilot, flux de paquets) et déconnectez la session Claude sur claude.ai ;
4. `docker compose up -d`, puis `check.ps1 -Name monprojet`. Les agents restent installés (ils sont dans l'image) : il faut seulement se reconnecter.

## Ouvrir un site à la boîte

1. Éditez `dev-infra\monprojet\gateway\allowed-domains.txt`. Retirez le `#` devant une ligne, ou ajoutez un domaine. Un point initial (`.exemple.com`) inclut les sous-domaines.
2. Depuis `dev-infra\monprojet`, lancez :

   ```powershell
   docker compose up -d --build gateway
   ```

N'ouvrez que le nécessaire : chaque domaine ouvert est un endroit où un agent peut envoyer des données.

**Trouver le domaine qui manque.** Quand une commande échoue ou reste bloquée (restauration, appel d'API, extension), la passerelle note chaque refus. Depuis `dev-infra\monprojet` :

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

```powershell
powershell -ExecutionPolicy Bypass -File check.ps1 -Name monprojet
```

Ce que fait le script : il vérifie 23 points, vus de Windows et de l'intérieur de la boîte, plus un 24e si `dev-infra` est un dépôt Git (aucun secret suivi).

- aucun dossier Windows partagé ;
- aucun privilège ;
- réseau interne sans Internet ;
- ports limités à `127.0.0.1` ;
- Docker Desktop 4.44.3 ou plus récent, API Docker ni exposée sur `localhost:2375`, ni joignable depuis la boîte ou la passerelle ;
- compte SQL limité à sa base (point sauté pour une boîte sans base) ;
- utilisateur ordinaire, sans `sudo` ni Docker ;
- pas d'accès direct à Internet, ni de résolution DNS externe ;
- Windows injoignable ;
- site non autorisé refusé ;
- NuGet, npm et SQL joignables (SQL au contraire injoignable pour une boîte sans base).

Le code de sortie vaut 0 si tout est conforme. À lancer après toute modification faite à la main.

Il vérifie aussi les réglages VS Code sur Windows. S'il en manque, il affiche un avertissement en jaune, sans le compter comme une erreur de la boîte.

## Sauvegarder une base

```powershell
powershell -ExecutionPolicy Bypass -File backup_db.ps1 -Name monprojet
```

| Paramètre | Par défaut | Rôle |
|---|---|---|
| `-Name` | (obligatoire) | Base à sauvegarder. |
| `-Destination` | `dev-infra\backups` | Dossier Windows. Dans un dépôt Git, le fichier `.bak` doit y être ignoré, sinon le script s'arrête. |

Ce que fait le script :

1. **Fait une sauvegarde complète « copy-only »** : compressée, avec sommes de contrôle, sans perturber d'autres sauvegardes.
2. **Vérifie le fichier** (`RESTORE VERIFYONLY`).
3. **Le copie dans `<Destination>\monprojet-AAAAMMJJ-HHMMSS.bak`**, puis l'efface du conteneur.

Le fichier contient toutes les données de la base : gardez-le hors de Git et de tout partage.

Pour restaurer, passez par SSMS : connectez-vous en `sa`, puis faites un clic droit sur *Bases de données* › *Restaurer*. Il faut d'abord copier le fichier dans le conteneur :

```powershell
docker compose cp ..\backups\monprojet-xxx.bak sql:/tmp/
```

Cette commande se lance depuis `dev-infra\transverse`. Dans SSMS, choisissez ensuite *Périphérique* › `/tmp/monprojet-xxx.bak`.

**Dès la restauration terminée**, effacez la copie :

```powershell
docker compose exec -u root sql rm /tmp/monprojet-xxx.bak
```

Ne la laissez pas traîner : tant qu'elle est dans le conteneur SQL, le compte de **n'importe quelle** base peut la restaurer sous un autre nom, et lire toutes ses données. Ce droit vient de `CREATE ANY DATABASE`, donné pour les bases de tests. Copiez le fichier juste avant de restaurer, pas à l'avance.

## Supprimer une application

```powershell
powershell -ExecutionPolicy Bypass -File remove_project.ps1 -Name monprojet
```

| Paramètre | Rôle |
|---|---|
| `-Name` | Projet à supprimer. |
| `-KeepDatabase` | Garde la base, son compte et son fichier, pour une nouvelle boîte plus tard. |

Ce que fait le script :

1. **Fait l'inventaire** de ce qui sera supprimé :
   - conteneurs, volumes, réseaux, images et dossier ;
   - réseau SQL ;
   - base, bases de tests créées par son compte, compte SQL et fichier `.env`.

   Il signale en rouge le **code non commité ou non poussé** dans la boîte.
2. **Demande de retaper le nom du projet.** Sinon, rien n'est supprimé.
3. **Supprime** la boîte, puis le réseau SQL (SQL est coupé quelques secondes), puis la base.
4. **Vérifie** qu'il ne reste rien.

Irréversible : sauvegardez la base et poussez le code avant.

Si la boîte n'existe plus mais que la base reste, la même commande supprime la base seule.

## Se connecter avec VS Code

C'est la façon prévue de travailler. La fenêtre VS Code reste sur Windows, mais l'éditeur de code, le terminal, la compilation, le débogage et les extensions de code tournent **dans la boîte**, grâce à l'extension Dev Containers.

### Régler VS Code, une fois par poste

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

La liste des réglages est dans `templates\app\vscode\settings-windows.json`. Pour VS Code Insiders, définissez d'abord `$env:DEVINFRA_VSCODE_USER = "$env:APPDATA\Code - Insiders\User"`.

### Extensions de la boîte

```powershell
powershell -ExecutionPolicy Bypass -File configure_plugins_vscode.ps1 -Name monprojet
```

`create_app_container.ps1` et `agents.ps1` lancent ce script eux-mêmes. Il sert seulement à remettre la configuration en place.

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

**Lancement.** Copiez `<projet>\vscode\launch.json` et `tasks.json` dans le `.vscode\` du dépôt. **F5** › « API + Angular » lance l'API et l'interface dans la boîte, sur les bons ports. Ouvrez ensuite `http://localhost:<UiPort>` dans votre navigateur Windows. Si rien ne répond, voir « Lancer l'application sur les bons ports ».

Vous pouvez ouvrir plusieurs fenêtres VS Code sur la même boîte. Chacune peut avoir sa propre session Claude Code.

**Limites :**

| Limite | Explication |
|---|---|
| **La fenêtre VS Code est sur Windows** | Les extensions d'interface (thèmes, raccourcis) et le presse-papiers sont sur Windows. Une extension installée en *Local* travaille sur Windows, pas dans la boîte. |
| **Connexions transmises par VS Code** | Si vous vous connectez à un compte dans VS Code, par exemple GitHub pour Copilot Chat, VS Code peut transmettre ce jeton aux extensions de la boîte. N'y connectez que des comptes aux droits limités. |
| **Sites des extensions** | Une extension qui appelle un service (Copilot, Claude, SonarQube…) passe par la passerelle. Il faut ouvrir son domaine (voir « Ouvrir un site à la boîte »). Sinon, elle échoue sans toujours dire pourquoi. |
| **Fichiers du dépôt écrits par un agent** | Un agent peut modifier `.vscode/tasks.json` ou `launch.json`. Ces tâches s'exécutent dans la boîte, pas sur Windows, mais relisez-les avant de lancer F5 ou une tâche. Gardez la confiance de l'espace de travail (*Workspace Trust*) activée. |
| **Ports** | Seuls l'interface et l'API (`UiPort`, `ApiPort`) arrivent jusqu'à Windows, par la passerelle. Un autre port de la boîte demande un transfert manuel (vue *Ports*), qui reste limité à votre poste. |
| **Reconstruction** | `agents.ps1` et `docker compose up -d --build` recréent la boîte. VS Code se déconnecte et demande de recharger la fenêtre. Le code et les extensions sont gardés dans les volumes. |
| **Le code n'est pas sur Windows** | Il est dans le volume `<projet>-code`. On le récupère par Git (push) ou par `docker compose cp`. Pas d'explorateur Windows ni d'outil Windows directement sur les fichiers. |

## Se connecter avec Visual Studio

Visual Studio (Windows) **ne sait pas travailler dans la boîte**. Il n'a pas d'équivalent de Dev Containers : il ouvre des solutions situées sur Windows, et compile et exécute sur Windows. Ses outils conteneurs (*Container Tools*) font l'inverse : ils construisent un conteneur à partir d'un code qui est sur Windows, et y montent ce code.

Ce qui fonctionne sans casser l'isolation :

| Usage | Comment |
|---|---|
| **Base de données** | *Affichage › Explorateur d'objets SQL Server* › *Ajouter SQL Server* : serveur `127.0.0.1,<SqlPort>`, authentification SQL Server, puis cocher *Faire confiance au certificat du serveur*. Utilisez le compte `<base>_app` (mot de passe dans `transverse\databases\<base>.env`) plutôt que `sa`. |
| **Appeler l'API** | Un fichier `.http`, ou le navigateur, sur `http://localhost:<ApiPort>`, qui passe par la passerelle. |
| **Relire le code** | Sur le site du dépôt (pull request GitHub ou Azure DevOps), pas dans Visual Studio : voir ci-dessous. |

À éviter, parce que cela casse l'isolation :

- **Ouvrir dans Visual Studio sur Windows le code écrit dans la boîte**, que ce soit un clone ou le volume lu à travers `\\wsl.localhost\docker-desktop…`. Il suffit d'ouvrir la solution : Visual Studio lance aussitôt la restauration NuGet et une compilation en arrière-plan. Celles-ci exécutent les cibles MSBuild du dépôt, puis la compilation, les tests et les scripts `npm` (`postinstall`) font de même, sur Windows et avec vos droits. Un agent pourrait y avoir glissé du code, et ce code s'exécuterait hors de la boîte.
- **Activer *Container Tools* ou *Docker Compose* de Visual Studio sur ce code.** Ils montent un dossier Windows dans un conteneur, et ce conteneur n'est ni la boîte ni derrière sa passerelle.

**Déboguer la boîte depuis Visual Studio** (*Déboguer › Attacher au processus*, type de connexion *Docker (Linux Container)*) est possible en théorie, mais **non testé ici**. Le débogueur doit être installé dans la boîte, alors qu'elle n'accède pas à Internet. Les sources ne sont pas sur Windows, ce qui empêche le pas à pas. Et la boîte n'a aucun privilège système. Pour déboguer, utilisez VS Code.

En résumé : VS Code pour écrire, compiler et déboguer dans la boîte ; Visual Studio seulement pour la base de données et les appels d'API ; la relecture du code sur le site du dépôt.

---

## Aide-mémoire Docker Compose

Chaque commande se lance **dans le dossier indiqué** : `dev-infra\transverse` pour SQL, `dev-infra\<projet>` pour une boîte.

**État et journaux**

| Commande | Effet |
|---|---|
| `docker compose ps` | Conteneurs du dossier et leur état |
| `docker compose logs -f` | Journaux en continu (`Ctrl+C` pour quitter) |
| `docker compose logs sql` | Journaux de SQL Server (dans `transverse`) |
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

Après un redémarrage du PC, tout repart seul (`restart: unless-stopped`) dès que Docker Desktop est lancé. Un conteneur arrêté à la main avec `stop` reste arrêté.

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
| `docker volume ls` | Volumes : `<projet>-code`, `<projet>-home`, `<infra>-sql-data` |
| `docker system df` | Place prise par Docker |
| `docker builder prune` | Vide le cache de construction (sans toucher aux volumes) |

**À ne pas faire**

- `docker compose down -v` : supprime les volumes, donc le code ou les bases. Pour supprimer un projet, utilisez `remove_project.ps1`.
- Ajouter dans un `compose.yaml` un dossier Windows (`C:\...:/...`), `docker.sock`, `privileged: true` ou un port sans `127.0.0.1:`. Cela casserait l'isolation, et `check.ps1` le signalerait.
