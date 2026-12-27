# Cubic Odyssey Dedicated Server
# SteamAppID serveur : 3858450 | Binaire Windows via Wine
FROM cm2network/steamcmd:root

# Wine + Xvfb : requis car CubicOdysseyServer.exe est un binaire Windows.
# Wine vient de WineHQ : avec Wine 10.0 (Debian), le serveur n'ouvrait aucune
# connexion UDP à l'arrivée d'un joueur.
# --no-install-recommends : évite les paquets inutiles sur un serveur sans écran.
ARG WINE_VERSION=11.0.0.0~trixie-1
RUN dpkg --add-architecture i386 \
    && apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates wget \
    && mkdir -pm755 /etc/apt/keyrings \
    && wget -qO /etc/apt/keyrings/winehq-archive.key https://dl.winehq.org/wine-builds/winehq.key \
    && wget -qNP /etc/apt/sources.list.d/ https://dl.winehq.org/wine-builds/debian/dists/trixie/winehq-trixie.sources \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        gosu procps xvfb xauth winbind \
        winehq-stable=${WINE_VERSION} \
        wine-stable=${WINE_VERSION} \
        wine-stable-amd64=${WINE_VERSION} \
        wine-stable-i386=${WINE_VERSION} \
    && rm -rf /var/lib/apt/lists/*

ENV SERVER_DIR="/home/steam/cubic-odyssey_server"

COPY --chown=steam:steam start_server.sh /home/steam/start_server.sh
RUN chmod +x /home/steam/start_server.sh

# Dossier de l'écran virtuel : Xvfb ne peut pas le créer lui-même sans root
RUN mkdir -p /tmp/.X11-unix && chmod 1777 /tmp/.X11-unix

WORKDIR /home/steam

# Plage de ports par défaut du docker-compose.yml (configurable via STARTING_PORT/ENDING_PORT)
EXPOSE 7774-7777/udp

ENTRYPOINT ["/home/steam/start_server.sh"]
