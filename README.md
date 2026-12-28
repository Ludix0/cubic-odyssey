# Cubic Odyssey — Dedicated Server (Docker)

🇬🇧 [English](#english) | 🇫🇷 [Français](#français)

---

## English

Docker container to host a **Cubic Odyssey** dedicated server (SteamCMD App ID `3858450`, Windows dedicated server build). Because the server binary (`CubicOdysseyServer.exe`) is Windows-only, the container runs it through **Wine** on a virtual display (Xvfb). The binary and its dependencies are downloaded and kept up to date automatically via SteamCMD, and everything runs as an unprivileged user (`steam`, remapped to your host `PUID`/`PGID`).

- Docker Hub image: [`ludix0/cubic-odyssey`](https://hub.docker.com/r/ludix0/cubic-odyssey)
- Networking: dedicated Docker network (the Compose default). Do not use `network_mode: host` on a machine with many Docker networks: the game opens one socket per network card, falls behind and disconnects players (see below)
- Ports used: UDP `7774`–`7777` (game connection range, configurable)
- Runs without root: `user:` in the compose file, no capabilities. The volume folders must exist and belong to `PUID`/`PGID`. If your `PUID` is not `1000`, remove `user:`, `cap_drop` and `security_opt`: the container then starts as root only to fix permissions, and drops root before starting anything
- Wine 11 (WineHQ) is required: with Debian's Wine 10.0 the server started but no player could connect

### Requirements

- Docker + Docker Compose
- Roughly **10–15 GB** of free disk space (server files + Wine prefix + SteamCMD)
- If the server must be reachable from the internet, forward the UDP ports listed above on your router to the machine running the container

### Method 1 — Quick install from Docker Hub (recommended)

```bash
mkdir -p ~/cubic-odyssey && cd ~/cubic-odyssey
mkdir -p ~/volumes/cubic-odyssey/{filesServer,config,wine11} ~/volumes/steamcmd
```

Create a `.env` file (`id -u` and `id -g` give your IDs):

```
PUID=1000
PGID=1000
TZ=Europe/Paris
password=change-me
maxPlayers=4
```

Create a `docker-compose.yml`:

```yaml
services:
  cubic-odyssey:
    image: ludix0/cubic-odyssey:latest
    container_name: cubic-odyssey
    restart: unless-stopped
    user: "${PUID:?}:${PGID:?}"
    cap_drop:
      - ALL
    security_opt:
      - no-new-privileges:true
    stop_grace_period: 90s
    tty: true
    ports:
      - "7774-7777:7774-7777/udp"
    volumes:
      - ${HOME}/volumes/cubic-odyssey/filesServer:/home/steam/cubic-odyssey_server
      - ${HOME}/volumes/cubic-odyssey/config:/home/steam/config
      - ${HOME}/volumes/cubic-odyssey/wine11:/home/steam/.wine
      - ${HOME}/volumes/steamcmd:/home/steam/steamcmd
    environment:
      - PUID=${PUID}
      - PGID=${PGID}
      - UPDATE_ON_START=true
      - SERVER_NAME=Ludix_CubicOdyssey_FR
      - SERVER_PASSWORD=${password}
      - MAX_PLAYERS=${maxPlayers}
      - GALAXY_SEED=
      - GAME_MODE=ADVENTURE
      - STARTING_PORT=7774
      - ENDING_PORT=7777
      - ALLOW_RELAYING=TRUE
      - PRIVATE_SERVER=FALSE
      - TZ=${TZ}
```

```bash
docker compose up -d
docker compose logs -f
```

### Method 2 — Build from source (GitHub)

```bash
git clone https://github.com/Ludix0/cubic-odyssey.git
cd cubic-odyssey
cp .env.example .env   # then edit it
mkdir -p ~/volumes/cubic-odyssey/{filesServer,config,wine11} ~/volumes/steamcmd
docker build -t ludix0/cubic-odyssey:latest .
docker compose up -d
```

### Environment variables

| Variable | Required | Description |
|----------|----------|--------------|
| `PUID` | Recommended | Host user ID the container's `steam` user is remapped to, for correct volume permissions |
| `PGID` | Recommended | Host group ID the container's `steam` user is remapped to |
| `UPDATE_ON_START` | No | Set to `true` to force a SteamCMD update/validate on every container start (otherwise it only updates if the server binary is missing) |
| `SERVER_NAME` | No | Server name shown in the server list (default `Ludix_CubicOdyssey_FR`) |
| `SERVER_PASSWORD` | No | Password required to join the server (default: none) |
| `MAX_PLAYERS` | No | Maximum number of concurrent players (default `4`) |
| `GALAXY_SEED` | No | Seed used for galaxy/world generation (default: empty, the game's own seed). Do not change it on an existing world |
| `GAME_MODE` | No | `ADVENTURE` or `CREATIVE` (default `ADVENTURE`) |
| `STARTING_PORT` | No | First UDP port of the game connection range (default `27001`) |
| `ENDING_PORT` | No | Last UDP port of the game connection range (default `27004`) |
| `ALLOW_RELAYING` | No | `TRUE`/`FALSE` — use Epic relays when a direct connection fails (default `FALSE`, `TRUE` recommended) |
| `PRIVATE_SERVER` | No | `TRUE` hides the server from the public server list; it stays joinable only via the Lobby Key (default `FALSE`) |
| `SERVER_MANIFEST` | No | Pin an older server version by Steam manifest ID (default: empty, latest version) |
| `WINE_TRACE` | No | Wine network debug channels, written to `config/wine-trace.log` (default: empty) |
| `TZ` | No | Container timezone, e.g. `Europe/Paris` |

### Start a new map

1. In `~/volumes/cubic-odyssey/config/new-start.txt`, set `NEW_GAME=yes`.
2. Run `docker compose restart`.

Players (`cl_*` files) are kept; planets, buildings and quests start over. The previous save is moved to `filesServer/save_server.avant-carte-DATE`, not deleted. The file goes back to `no` automatically. The galaxy may stay the same unless `GALAXY_SEED` is changed.

### Volumes

| Volume | Content |
|--------|---------|
| `/home/steam/cubic-odyssey_server` | Server binary (`CubicOdysseyServer.exe`), save data and generated `server_config.txt` |
| `/home/steam/.wine` | Persistent Wine prefix used to run the Windows server binary |
| `/home/steam/steamcmd` | Shared SteamCMD installation used to download and update the server |
| `~/volumes/cubic-odyssey/config` | `new-start.txt` (start a new map) |

### Ports

| Port | Protocol | Usage |
|------|----------|-------|
| `7774`–`7777` (configurable via `STARTING_PORT`/`ENDING_PORT`) | UDP | Game connection port range (if you change it, change `ports:` too) |

### If players get disconnected while playing

Check that the container does not use `network_mode: host`. On a host with 29 network cards (mostly Docker bridges), players were disconnected after 13 to 65 minutes. With the dedicated network, one player stayed connected for almost 4 hours over the internet. Joining from the same local network as the server has not been re-tested with this setup.

### If players get a connection timeout

The game uses Epic Online Services peer-to-peer connections (STUN over UDP). Behind pfSense:

- **Snort** with *Block Offenders*: suppress `1:2016149` and `1:2033078` (informational STUN rules), otherwise player addresses get blocked.
- **Firewall**: allow outbound UDP from the server, source ports `7774`–`7777`, to the internet (Epic uses port `3478`, but players can be on any port).
- **Outbound NAT**: add a rule for the server (UDP) with *Static Port* enabled.
- Joining with the Lobby Key may not ask for the password: the game then reports a wrong password.

---

## Français

Conteneur Docker permettant d'héberger un serveur dédié **Cubic Odyssey** (App ID SteamCMD `3858450`, build serveur dédié Windows). Le binaire du serveur (`CubicOdysseyServer.exe`) étant exclusivement Windows, le conteneur l'exécute via **Wine** sur un affichage virtuel (Xvfb). Le binaire et ses dépendances sont téléchargés et mis à jour automatiquement via SteamCMD, le tout en tant qu'utilisateur non privilégié (`steam`, remappé sur vos `PUID`/`PGID` hôte).

- Image Docker Hub : [`ludix0/cubic-odyssey`](https://hub.docker.com/r/ludix0/cubic-odyssey)
- Réseau : réseau Docker dédié (celui créé par Compose). Ne pas utiliser `network_mode: host` sur une machine qui a beaucoup de réseaux Docker : le jeu ouvre une connexion par carte réseau, prend du retard et éjecte les joueurs (voir plus bas)
- Ports utilisés : UDP `7774`–`7777` (plage de connexion du jeu, configurable)
- Fonctionne sans root : `user:` dans le fichier compose, aucun droit spécial. Les dossiers des volumes doivent exister et appartenir à `PUID`/`PGID`. Si votre `PUID` n'est pas `1000`, retirer `user:`, `cap_drop` et `security_opt` : le conteneur démarre alors en root seulement pour régler les droits, puis quitte root avant de lancer quoi que ce soit
- Wine 11 (WineHQ) est nécessaire : avec Wine 10.0 de Debian, le serveur démarrait mais aucun joueur ne pouvait se connecter

### Prérequis

- Docker + Docker Compose
- Environ **10 à 15 Go** d'espace disque libre (fichiers serveur + préfixe Wine + SteamCMD)
- Si le serveur doit être accessible depuis internet, rediriger sur votre routeur les ports UDP listés ci-dessus vers la machine hébergeant le conteneur

### Méthode 1 — Installation rapide depuis Docker Hub (recommandée)

```bash
mkdir -p ~/cubic-odyssey && cd ~/cubic-odyssey
mkdir -p ~/volumes/cubic-odyssey/{filesServer,config,wine11} ~/volumes/steamcmd
```

Créer un fichier `.env` (`id -u` et `id -g` donnent vos identifiants) :

```
PUID=1000
PGID=1000
TZ=Europe/Paris
password=a-changer
maxPlayers=4
```

Créer un `docker-compose.yml` :

```yaml
services:
  cubic-odyssey:
    image: ludix0/cubic-odyssey:latest
    container_name: cubic-odyssey
    restart: unless-stopped
    user: "${PUID:?}:${PGID:?}"
    cap_drop:
      - ALL
    security_opt:
      - no-new-privileges:true
    stop_grace_period: 90s
    tty: true
    ports:
      - "7774-7777:7774-7777/udp"
    volumes:
      - ${HOME}/volumes/cubic-odyssey/filesServer:/home/steam/cubic-odyssey_server
      - ${HOME}/volumes/cubic-odyssey/config:/home/steam/config
      - ${HOME}/volumes/cubic-odyssey/wine11:/home/steam/.wine
      - ${HOME}/volumes/steamcmd:/home/steam/steamcmd
    environment:
      - PUID=${PUID}
      - PGID=${PGID}
      - UPDATE_ON_START=true
      - SERVER_NAME=Ludix_CubicOdyssey_FR
      - SERVER_PASSWORD=${password}
      - MAX_PLAYERS=${maxPlayers}
      - GALAXY_SEED=
      - GAME_MODE=ADVENTURE
      - STARTING_PORT=7774
      - ENDING_PORT=7777
      - ALLOW_RELAYING=TRUE
      - PRIVATE_SERVER=FALSE
      - TZ=${TZ}
```

```bash
docker compose up -d
docker compose logs -f
```

### Méthode 2 — Build depuis les sources (GitHub)

```bash
git clone https://github.com/Ludix0/cubic-odyssey.git
cd cubic-odyssey
cp .env.example .env   # puis le modifier
mkdir -p ~/volumes/cubic-odyssey/{filesServer,config,wine11} ~/volumes/steamcmd
docker build -t ludix0/cubic-odyssey:latest .
docker compose up -d
```

### Variables d'environnement

| Variable | Requise | Description |
|----------|---------|--------------|
| `PUID` | Recommandé | UID hôte vers lequel l'utilisateur `steam` du conteneur est remappé, pour des permissions de volumes correctes |
| `PGID` | Recommandé | GID hôte vers lequel l'utilisateur `steam` du conteneur est remappé |
| `UPDATE_ON_START` | Non | Mettre à `true` pour forcer une mise à jour/validation SteamCMD à chaque démarrage du conteneur (sinon, la mise à jour n'a lieu que si le binaire du serveur est absent) |
| `SERVER_NAME` | Non | Nom du serveur affiché dans la liste des serveurs (défaut `Ludix_CubicOdyssey_FR`) |
| `SERVER_PASSWORD` | Non | Mot de passe requis pour rejoindre le serveur (défaut : aucun) |
| `MAX_PLAYERS` | Non | Nombre maximum de joueurs simultanés (défaut `4`) |
| `GALAXY_SEED` | Non | Graine utilisée pour la génération de la galaxie/du monde (défaut : vide, graine propre au jeu). Ne pas la changer sur une partie existante |
| `GAME_MODE` | Non | `ADVENTURE` ou `CREATIVE` (défaut `ADVENTURE`) |
| `STARTING_PORT` | Non | Premier port UDP de la plage de connexion du jeu (défaut `27001`) |
| `ENDING_PORT` | Non | Dernier port UDP de la plage de connexion du jeu (défaut `27004`) |
| `ALLOW_RELAYING` | Non | `TRUE`/`FALSE` — passer par les relais Epic si la liaison directe échoue (défaut `FALSE`, `TRUE` conseillé) |
| `PRIVATE_SERVER` | Non | `TRUE` masque le serveur de la liste publique ; rejoignable uniquement via la Lobby Key (défaut `FALSE`) |
| `SERVER_MANIFEST` | Non | Figer une ancienne version du serveur par son identifiant Steam (défaut : vide, dernière version) |
| `WINE_TRACE` | Non | Diagnostic réseau Wine, écrit dans `config/wine-trace.log` (défaut : vide) |
| `TZ` | Non | Fuseau horaire du conteneur, par ex. `Europe/Paris` |

### Commencer une nouvelle carte

1. Dans `~/volumes/cubic-odyssey/config/new-start.txt`, mettre `NEW_GAME=yes`.
2. Lancer `docker compose restart`.

Les joueurs (fichiers `cl_*`) sont conservés ; planètes, constructions et quêtes repartent de zéro. L'ancienne partie est rangée dans `filesServer/save_server.avant-carte-DATE`, pas supprimée. Le fichier revient à `no` tout seul. La galaxie peut rester la même si `GALAXY_SEED` ne change pas.

### Volumes

| Volume | Contenu |
|--------|---------|
| `/home/steam/cubic-odyssey_server` | Binaire du serveur (`CubicOdysseyServer.exe`), données de sauvegarde et `server_config.txt` généré |
| `/home/steam/.wine` | Préfixe Wine persistant utilisé pour exécuter le binaire Windows du serveur |
| `/home/steam/steamcmd` | Installation SteamCMD partagée, utilisée pour télécharger et mettre à jour le serveur |
| `~/volumes/cubic-odyssey/config` | `new-start.txt` (nouvelle carte) |

### Ports

| Port | Protocole | Usage |
|------|-----------|-------|
| `7774`–`7777` (configurable via `STARTING_PORT`/`ENDING_PORT`) | UDP | Plage de ports de connexion du jeu (si vous la changez, changer aussi `ports:`) |

### Si les joueurs sont éjectés en cours de partie

Vérifier que le conteneur n'utilise pas `network_mode: host`. Sur une machine à 29 cartes réseau (surtout des réseaux Docker), les joueurs étaient éjectés après 13 à 65 minutes. Avec le réseau dédié, un joueur est resté connecté presque 4 heures par internet. La connexion depuis le même réseau local que le serveur n'a pas encore été retestée avec ce réglage.

### Si les joueurs ont « délai dépassé »

Le jeu utilise des liaisons directes par Epic Online Services (STUN en UDP). Derrière pfSense :

- **Snort** avec *Block Offenders* : ajouter `1:2016149` et `1:2033078` à la Suppress List (règles STUN d'information), sinon l'adresse des joueurs est bloquée.
- **Pare-feu** : autoriser l'UDP sortant du serveur, ports source `7774`–`7777`, vers internet (Epic utilise le port `3478`, mais les joueurs peuvent être sur n'importe quel port).
- **NAT sortant** : ajouter une règle pour le serveur (UDP) avec *Port statique* coché.
- Avec la Lobby Key, le jeu peut ne pas demander le mot de passe : il affiche alors « mot de passe incorrect ».
