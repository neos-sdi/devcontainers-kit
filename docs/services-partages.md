[← Retour au README](../README.md)

# Partager des services entre boîtes

Un dossier autonome de services partagés, auquel on relie ensuite des boîtes. Les services sont choisis dans le **catalogue du kit** (`kit\templates\shared\catalog`). Depuis le dossier du kit :

```powershell
powershell -ExecutionPolicy Bypass -File create_shared.ps1 -Path C:\dev
```

Sans `-Services`, le script affiche le catalogue et demande lesquels installer, par numéro ou par nom (Entrée : tous). Il crée **`C:\dev\shared`** et y démarre les services choisis :

| Service | Image | Depuis une boîte reliée | Depuis Windows |
|---|---|---|---|
| `sql` : SQL Server 2022 Developer | `mssql/server:2022-CU27-GDR2` | `sql,1433` | `127.0.0.1,<SQL_PORT>` (14333 et suivants) |
| `postgres` : PostgreSQL 17, avec pgAdmin | `postgres:17.12` | `postgres:5432` | `127.0.0.1:<PG_PORT>` (15432 et suivants) |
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

Les mots de passe d'administration sont générés dans `shared\.env` : `sa` pour SQL Server, `postgres` pour Postgres, `admin@example.com` pour pgAdmin, `admin` pour Keycloak et SonarQube, et, pour OpenBao, la clé de descellement et le jeton root. À la première installation :

- OpenBao est initialisé, descellé, et son moteur `secret/` (kv v2) est activé ;
- SonarQube reçoit sa base dans Postgres, le mot de passe par défaut d'`admin` est remplacé, et la connexion est exigée pour tout consulter.

Pour administrer SQL Server avec SSMS ou Azure Data Studio : serveur `127.0.0.1,<SQL_PORT>`, compte `sa` avec `MSSQL_SA_PASSWORD` de `shared\.env`, et cocher « Faire confiance au certificat du serveur ».

**pgAdmin est installé avec Postgres**, sur `http://localhost:15050` : compte `admin@example.com`, mot de passe `PGADMIN_PASSWORD` de `shared\.env`. La connexion « Postgres partage » y est déjà déclarée et ne demande pas le mot de passe de `postgres`. Qui se connecte à pgAdmin accède donc à toutes les bases ; aucune boîte ne peut le joindre.

- Si le port 15050 est pris (second dossier partagé, par exemple), donnez-en un autre avec `PGADMIN_PORT` : dans `shared\.env` pour un dossier existant, ou en variable d'environnement au premier lancement.
- Un dossier créé avant l'ajout de pgAdmin garde son `services\postgres\compose.yaml` : pour obtenir pgAdmin, reportez-y la version du catalogue, puis relancez `create_shared.ps1`.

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

## Relier une boîte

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

## À savoir

- **Après un redémarrage du PC ou de Docker Desktop**, lancez `unseal.ps1` depuis `shared`. OpenBao se rescelle à chaque redémarrage de son conteneur.
- **Keycloak émet ses jetons au nom de `http://localhost:<KC_PORT>`**, l'adresse vue par le navigateur Windows. L'API de la boîte lit les métadonnées par `http://keycloak:8080` et doit accepter l'émetteur `KEYCLOAK_ISSUER`.
- **Le jeton OpenBao expire s'il n'est pas renouvelé pendant 32 jours.** Relancez alors `attach_box.ps1`.
- **SonarQube peut prendre jusqu'à 4 Go de mémoire** (plafond réglable par `SONAR_MEM_LIMIT` dans `shared\.env`, par exemple `3g`) et une à deux minutes pour démarrer.
- **Détacher un service se fait à la main**, dans l'ordre donné par `shared\LISEZMOI.md`. `attach_box.ps1` refuse de retirer un service déjà relié.
- **Sauvegardes** : pas de script. Utilisez SSMS (sauvegarde « copy-only ») ou `pg_dump` depuis Windows, et gardez les fichiers hors de Git.
- **Ni `shared` ni ses `.env` ne doivent entrer dans une boîte ou dans un dépôt cloné dedans.**
