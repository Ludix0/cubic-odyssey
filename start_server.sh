#!/bin/bash

# ── 1. Jamais en root ──────────────────────────────────────────────────────
# Avec « user: » dans docker-compose.yml, tout tourne sans root dès le départ.
# Sans cette ligne, on prépare les droits puis on quitte root définitivement.
if [ "$(id -u)" = 0 ]; then
    if [ "${PUID:-1000}" = 0 ] || [ "${PGID:-1000}" = 0 ]; then
        echo "ERREUR : PUID et PGID ne doivent pas valoir 0 (root)." >&2
        exit 1
    fi
    groupmod -o -g "${PGID:-1000}" steam
    usermod -o -u "${PUID:-1000}" -g "${PGID:-1000}" steam
    chown -R steam:steam /home/steam/
    exec gosu steam "$0" "$@"
fi
echo "--- Serveur lancé sans root (UID $(id -u), GID $(id -g)) ---"

for dir in "$SERVER_DIR" /home/steam/config /home/steam/.wine /home/steam/steamcmd; do
    if [ ! -w "$dir" ]; then
        echo "ERREUR : $dir n'est pas modifiable par l'UID $(id -u). Sur la machine : sudo chown -R $(id -u):$(id -g) <dossier du volume>" >&2
        sleep 30   # évite une boucle de redémarrage trop rapide
        exit 1
    fi
done

# ── 2. Mise à jour via SteamCMD ───────────────────────────────────────────
MANIFEST="${SERVER_DIR}/steamapps/appmanifest_3858450.acf"

# StateFlags 4 = entièrement installé et à jour (6 = mise à jour encore requise)
is_up_to_date() { grep -qE '"StateFlags"[[:space:]]+"4"' "$MANIFEST" 2>/dev/null; }

update_server() {
    local try
    for try in 1 2 3; do
        # Dernier essai : on écarte la fiche Steam, ce qui force une vérification
        # complète des fichiers (les sauvegardes ne sont pas touchées).
        if [ "$try" = 3 ] && [ -f "$MANIFEST" ]; then
            mv -f "$MANIFEST" "$MANIFEST.bak"
        fi
        if /home/steam/steamcmd/steamcmd.sh \
            +@sSteamCmdForcePlatformType windows \
            +force_install_dir "${SERVER_DIR}" \
            +login anonymous \
            +app_update 3858450 validate \
            +quit && is_up_to_date; then
            rm -f "$PINNED_FILE"
            echo "--- Mise à jour réussie ---"
            return 0
        fi
        echo "--- Tentative $try/3 échouée ---"
        [ "$try" = 3 ] || sleep 10
    done
    return 1
}

# Version figée : SERVER_MANIFEST (docker-compose.yml) contient l'identifiant d'une
# ancienne version. Vide = dernière version.
PINNED_FILE="${SERVER_DIR}/.version_figee"

# Copie déposée à la main (Steam refuse les anciennes versions sans compte)
LOCAL_VERSION_DIR="/home/steam/config/version-figee"

download_pinned_version() {
    find /home/steam -type d -path '*/steamapps/content/app_3858450' -prune -exec rm -rf {} + 2>/dev/null
    echo "--- Téléchargement de la version figée ($SERVER_MANIFEST) ---"
    /home/steam/steamcmd/steamcmd.sh \
        +@sSteamCmdForcePlatformType windows \
        +login anonymous \
        +download_depot 3858450 3858451 "$SERVER_MANIFEST" \
        +quit | tee /tmp/depot.log
    grep -qi 'Depot download complete' /tmp/depot.log
}

install_pinned_version() {
    local content
    if [ "$(cat "$PINNED_FILE" 2>/dev/null)" = "$SERVER_MANIFEST" ]; then
        echo "--- Version figée déjà installée ($SERVER_MANIFEST) ---"
        return 0
    fi
    if [ -f "$LOCAL_VERSION_DIR/server/CubicOdysseyServer.exe" ]; then
        echo "--- Version figée : copie locale trouvée dans config/version-figee ---"
        content="$LOCAL_VERSION_DIR"
    elif download_pinned_version; then
        content=$(find /home/steam -type d -path '*/steamapps/content/app_3858450/depot_3858451' -print -quit 2>/dev/null)
    fi
    if [ ! -f "$content/server/CubicOdysseyServer.exe" ]; then
        echo "ERREUR : version $SERVER_MANIFEST introuvable, rien n'a été remplacé." >&2
        return 1
    fi
    # La partie d'une version plus récente peut être illisible : mise de côté, pas supprimée
    if [ -d "${SERVER_DIR}/save_server" ]; then
        mv "${SERVER_DIR}/save_server" "${SERVER_DIR}/save_server.avant-$(date +%Y%m%d-%H%M%S)" || return 1
    fi
    rm -f "$PINNED_FILE"
    cp -a "$content/." "${SERVER_DIR}/" || return 1
    echo "$SERVER_MANIFEST" | tee "$PINNED_FILE" > /dev/null
    [ "$content" = "$LOCAL_VERSION_DIR" ] || rm -rf "$content"
    echo "--- Version figée installée ---"
}

if [ -n "$SERVER_MANIFEST" ]; then
    if ! install_pinned_version; then
        echo "ERREUR : arrêt. Vider SERVER_MANIFEST pour revenir à la dernière version." >&2
        sleep 60   # évite une boucle de redémarrage trop rapide
        exit 1
    fi
elif [ "$UPDATE_ON_START" = "true" ] || [ -f "$PINNED_FILE" ] || [ ! -f "${SERVER_DIR}/server/CubicOdysseyServer.exe" ]; then
    echo "--- Mise à jour du serveur Cubic Odyssey (SteamCMD App: 3858450) ---"
    if ! update_server; then
        if [ ! -f "${SERVER_DIR}/server/CubicOdysseyServer.exe" ]; then
            echo "ERREUR : installation impossible, le serveur ne peut pas démarrer." >&2
            exit 1
        fi
        echo "--- ATTENTION : mise à jour échouée, démarrage avec l'ANCIENNE version ---"
    fi
else
    echo "--- Saut de la mise à jour (UPDATE_ON_START=false) ---"
fi

# ── 3. Génération du fichier de configuration ─────────────────────────────
# Le jeu lit config/server_config.txt à la RACINE de ses fichiers (à côté de data/
# et save_server/), pas dans server/config/ : placé là, il était ignoré.
CONFIG_FILE="${SERVER_DIR}/config/server_config.txt"
mkdir -p "${SERVER_DIR}/config"
rm -f "${SERVER_DIR}/server/config/server_config.txt"

# GALAXY_SEED vide = ligne absente, le jeu garde sa graine par défaut
cat > "$CONFIG_FILE" << EOF
GameParams
{
    m_server ServerParams
    {
        startingPort ${STARTING_PORT:-27001}
        endingPort ${ENDING_PORT:-27004}
        serverName "${SERVER_NAME:-Ludix_CubicOdyssey_FR}"
        serverPassword "${SERVER_PASSWORD}"
        maxPlayers ${MAX_PLAYERS:-4}
${GALAXY_SEED:+        galaxySeed ${GALAXY_SEED}
}        allowRelaying ${ALLOW_RELAYING:-FALSE}
        privateServer ${PRIVATE_SERVER:-FALSE}
        enableCrashDumps FALSE
        enableLogging TRUE
    }
}
EOF

chmod 640 "$CONFIG_FILE"

# Le jeu ne crée pas lui-même ce dossier : sans lui, la partie n'est PAS
# sauvegardée (« Save NOT promoted (temp write failed) » dans les logs).
mkdir -p "${SERVER_DIR}/save_server/0/0"

# ── 4. Affichage virtuel (requis par Wine pour les .exe headless) ──────────
rm -f /tmp/.X99-lock
Xvfb :99 -screen 0 1024x768x16 &
export DISPLAY=:99
# Pas de fenêtre « installer Mono/Gecko » : personne ne pourrait y répondre
export WINEDLLOVERRIDES="mscoree,mshtml="
echo "--- Wine : $(wine --version) ---"
sleep 1

# ── Fichier de commande new-start.txt : nouvelle carte à la demande ────────
NEW_START_DIR="${NEW_START_DIR:-/home/steam/config}"
NEW_START_FILE="$NEW_START_DIR/new-start.txt"

ns_run() { "$@"; }

ns_write() {
    ns_run tee "$NEW_START_FILE" > /dev/null <<'TXT'
# Pour recommencer le monde : mettre yes, enregistrer, puis redémarrer le serveur.
# Les joueurs sont gardés (fichiers cl_*). Planètes, constructions et quêtes repartent de zéro.
# L'ancienne partie n'est pas effacée : elle est rangée dans filesServer/save_server.avant-carte-DATE.
# La galaxie peut rester la même : elle dépend de GALAXY_SEED dans docker-compose.yml.
# Le serveur remet « no » tout seul.

NEW_GAME=no
TXT
}

ns_read() {
    sed -nE 's/^[[:space:]]*NEW_GAME[[:space:]]*=[[:space:]]*([^[:space:]]*).*$/\1/Ip' \
        "$NEW_START_FILE" | tail -n 1 | tr '[:upper:]' '[:lower:]'
}

# Protège les caractères spéciaux d'un nom utilisé dans « find -name »
ns_glob() { printf '%s' "$1" | sed 's/[][*?\\]/\\&/g'; }

# Refuse un nom vide ou contenant un chemin : on ne supprime jamais au hasard
ns_name_ok() {
    case "$1" in
        ''|.|..|*/*) echo "ERREUR : nom de partie « $1 » invalide, rien n'est supprimé" >&2; return 1 ;;
    esac
}

# $1 = dossier, le reste = critères find désignant ce qui est supprimé
ns_delete() {
    local dir="$1"; shift
    [ -d "$dir" ] || return 0
    ns_run find "$dir" -mindepth 1 -maxdepth 1 "$@" -print -exec rm -rf {} +
}

# Les joueurs sont dans 0/0/cl_*, tout le reste est le monde. Les copies 0/1 à 0/9 doivent
# partir aussi : le jeu y reprend l'ancien monde s'il ne trouve rien dans 0/0.
delete_world() {
    local save="${SERVER_DIR}/save_server" old f
    if [ ! -d "$save" ]; then echo "--- Aucune partie à remplacer ---"; return 0; fi
    old="${save}.avant-carte-$(date +%Y%m%d-%H%M%S)"
    if [ -e "$old" ] || ! ns_run mv "$save" "$old"; then
        echo "ERREUR : impossible de mettre l'ancienne partie de côté" >&2
        return 1
    fi
    ns_run mkdir -p "$save/0/0" || return 1
    for f in "$old"/0/0/cl_*; do
        [ -f "$f" ] || continue
        if ! ns_run cp -p "$f" "$save/0/0/"; then
            echo "ERREUR : joueur non copié, l'ancienne partie est remise en place" >&2
            ns_run rm -rf "$save"
            ns_run mv "$old" "$save"
            return 1
        fi
        echo "Joueur conservé : ${f##*/}"
    done
    echo "--- Ancienne partie rangée dans ${old##*/} ---"
}

handle_new_game_request() {
    local answer
    mkdir -p "$NEW_START_DIR"
    if [ ! -f "$NEW_START_FILE" ] && ! ns_write; then
        echo "--- ATTENTION : impossible de créer $NEW_START_FILE, carte conservée ---"
        return 0
    fi
    answer=$(ns_read)
    case "$answer" in
        yes|oui)
            # « no » est remis AVANT de supprimer, sinon la carte serait
            # effacée à chaque démarrage.
            if ! ns_write || [ "$(ns_read)" != "no" ]; then
                echo "ERREUR : impossible de remettre « no » dans $NEW_START_FILE, rien n'a été supprimé." >&2
                exit 1
            fi
            echo "--- Nouvelle carte demandée (NEW_GAME=yes) ---"
            delete_world || echo "ERREUR : la carte n'a pas été entièrement supprimée, voir ci-dessus." >&2
            ;;
        no|non) echo "--- Carte conservée (NEW_GAME=no) ---" ;;
        *) echo "--- ATTENTION : valeur « $answer » non reconnue dans new-start.txt (yes/no), carte conservée ---" ;;
    esac
}
handle_new_game_request

# ── 5. Lancement du serveur via Wine ──────────────────────────────────────
cd ${SERVER_DIR}/server

GAME_PATTERN="CubicOdysseyServer.exe"
STOP_TIMEOUT="${STOP_TIMEOUT:-60}"

# Relaie « docker stop » au jeu et lui laisse le temps de se fermer.
stop_server() {
    local waited=0
    trap '' TERM INT
    echo "--- Arrêt demandé : signal envoyé au serveur ---"
    pkill -INT -f "$GAME_PATTERN"
    while pgrep -f "$GAME_PATTERN" > /dev/null; do
        if [ "$waited" -ge "$STOP_TIMEOUT" ]; then
            echo "--- ATTENTION : pas de réponse après ${STOP_TIMEOUT}s, arrêt forcé ---"
            pkill -KILL -f "$GAME_PATTERN"
            exit 1
        fi
        sleep 1
        waited=$((waited + 1))
    done
    echo "--- Serveur arrêté en ${waited}s ---"
    exit 0
}
trap stop_server TERM INT

# Diagnostic réseau (WINE_TRACE dans docker-compose.yml, vide en temps normal) :
# détail des appels réseau dans config/wine-trace.log, limité à 300 Mo.
if [ -n "$WINE_TRACE" ]; then
    echo "--- Diagnostic Wine actif ($WINE_TRACE) : voir config/wine-trace.log ---"
    export WINEDEBUG="$WINE_TRACE"
    exec 2> >(head -c 300M > "$NEW_START_DIR/wine-trace.log"; exec cat > /dev/null)
fi

# « sleep infinity » garde l'entrée du jeu ouverte (nécessaire à la connexion EOS).
# « env --default-signal » : bash fait ignorer SIGINT aux programmes lancés avec &.
env --default-signal=INT wine ./CubicOdysseyServer.exe \
    -Port=${STARTING_PORT:-27001} \
    -MaxPort=${ENDING_PORT:-27004} \
    -MaxNumPlayers=${MAX_PLAYERS:-4} \
    ${SERVER_PASSWORD:+-Password="$SERVER_PASSWORD"} \
    -Gamemode=${GAME_MODE:-ADVENTURE} \
    < <(exec sleep infinity) &
wait $!
