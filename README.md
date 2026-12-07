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

C'est tout pour une boîte seule. Si elle a besoin d'une base ou d'un fournisseur d'identité, voir [« Partager des services entre boîtes »](docs/services-partages.md#partager-des-services-entre-boîtes).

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
| **Secrets** | Les mots de passe du kit sont générés au hasard, rangés dans des fichiers `.env`, jamais affichés ni passés dans une ligne de commande. Ceux de l'application sont dans les user-secrets de la boîte (voir [« Gérer les secrets de l'application »](docs/secrets.md#gérer-les-secrets-de-lapplication)). |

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

## Documentation

| Je veux… | Voir |
|---|---|
| Créer, cloner, versionner ou supprimer une boîte | [docs/boites.md](docs/boites.md) |
| Me connecter avec VS Code ou Visual Studio | [docs/ides.md](docs/ides.md) |
| Gérer les secrets de l'application | [docs/secrets.md](docs/secrets.md) |
| Lancer l'application, dépanner les ports | [docs/application.md](docs/application.md) |
| Développer une application Electron | [docs/electron.md](docs/electron.md) |
| Partager une base ou un fournisseur d'identité entre boîtes | [docs/services-partages.md](docs/services-partages.md) |
| Ajouter un service au catalogue | [docs/catalogue.md](docs/catalogue.md) |
| Installer Claude Code ou GitHub Copilot, sécuriser une boîte | [docs/agents.md](docs/agents.md) |
| Ouvrir un site, utiliser un flux de paquets privé, contrôler l'isolation | [docs/reseau.md](docs/reseau.md) |
| Retrouver une commande Docker Compose | [docs/aide-memoire-docker.md](docs/aide-memoire-docker.md) |
