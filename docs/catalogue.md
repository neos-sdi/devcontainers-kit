[← Retour au README](../README.md)

# Ajouter un service au catalogue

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
