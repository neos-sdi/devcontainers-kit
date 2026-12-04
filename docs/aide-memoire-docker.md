[← Retour au README](../README.md)

# Aide-mémoire Docker Compose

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

- `docker compose down -v` : supprime les volumes, donc le code ou les bases. Pour supprimer une boîte, voir [« Supprimer une boîte »](boites.md#supprimer-une-boîte).
- Ajouter dans un `compose.yaml` un dossier Windows (`C:\...:/...`), `docker.sock`, `privileged: true` ou un port sans `127.0.0.1:`. Cela casserait l'isolation, et `check.ps1` le signalerait.
