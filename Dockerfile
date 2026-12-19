# syntax=docker/dockerfile:1
# NeoTech Reborn (Minecraft 1.21.1, NeoForge) dedicated server.
# The image contains no modpack files: the official server pack is downloaded
# from CurseForge when the container starts (the pack is "All Rights Reserved").
FROM eclipse-temurin:21-jre-noble

LABEL org.opencontainers.image.title="NeoTech Reborn Server" \
      org.opencontainers.image.description="Dedicated server for the NeoTech Reborn Minecraft modpack. Downloads the official server pack from CurseForge at runtime." \
      org.opencontainers.image.licenses="MIT"

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      ca-certificates curl jq unzip tini tzdata \
 && rm -rf /var/lib/apt/lists/*

ENV EULA="false" \
    JVM_OPTS="-Xms10G -Xmx10G" \
    MOTD="" \
    MAX_PLAYERS="20" \
    OPS="" \
    PACK_VERSION="latest" \
    CF_SERVER_PACK_FILE_ID="" \
    SERVER_PORT="25565" \
    PUID="99" \
    PGID="100" \
    UMASK="0002"

COPY --chmod=0755 scripts/ /opt/neotech/
RUN ln -s /opt/neotech/mc-cmd /usr/local/bin/mc-cmd

VOLUME ["/data"]
WORKDIR /data
EXPOSE 25565/tcp

# First start downloads ~1.7 GB and loads ~600 mods: allow plenty of time.
HEALTHCHECK --start-period=20m --interval=60s --timeout=10s --retries=3 \
  CMD ["/opt/neotech/healthcheck.sh"]

STOPSIGNAL SIGTERM
ENTRYPOINT ["/usr/bin/tini", "--", "/opt/neotech/entrypoint.sh"]
