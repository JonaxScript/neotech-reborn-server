# NeoTech Reborn Server for Docker and Unraid

An unofficial Docker image that runs a dedicated server for the
[NeoTech Reborn](https://www.curseforge.com/minecraft/modpacks/neotech-reborn)
modpack (Minecraft 1.21.1, NeoForge, about 600 mods). It comes with an Unraid
template for Community Applications.

The image contains no modpack files. On start-up the container downloads the
official server pack from CurseForge, installs it into `/data` and keeps it up
to date. The modpack is "All Rights Reserved" by its author and is not
redistributed here.

## Images

| Registry | Image |
|---|---|
| GitHub Container Registry (used by the Unraid template) | `ghcr.io/jonaxscript/neotech-reborn-server:latest` |
| Docker Hub | `jonaxio/neotech-reborn-server:latest` |

Both contain the same image for `linux/amd64` and `linux/arm64`. Prefer
ghcr.io: Docker Hub limits anonymous pulls per IP address.

## How the server pack is downloaded

| Setup | What the container installs | API key |
|---|---|---|
| Default | The server pack version built into the image (see [`scripts/pack-defaults.sh`](scripts/pack-defaults.sh)). Updated when you pull a newer image. | not needed |
| `CF_API_KEY` set | The newest pack release that has a server pack, checked on every start. Set `PACK_VERSION` to pin a version. | needed |
| `CF_SERVER_PACK_FILE_ID` set | Exactly this server pack file. | not needed |

Downloading a single server pack works without an API key. Finding the newest
version automatically needs the official CurseForge API, which needs a key.
You can get a free key at <https://console.curseforge.com>.

The pack author often publishes the client pack first and the server pack
later. "Newest" therefore means the newest release that already has a server
pack.

## Variables

| Variable | Default | Description |
|---|---|---|
| `EULA` | `false` | Must be `true` to accept the [Minecraft EULA](https://aka.ms/MinecraftEULA). |
| `JVM_OPTS` | `-Xms10G -Xmx10G` | Java options, mainly RAM. The pack's GC flags are added first, so anything set here overrides them. |
| `MOTD` | *(pack default)* | Server list description. Section-sign colour codes work; `\n` starts a second line. |
| `MAX_PLAYERS` | `20` | Maximum players online. |
| `OPS` | *(empty)* | Comma-separated player names that become operators (level 4). Names are only added, never removed. |
| `CF_API_KEY` | *(empty)* | Optional CurseForge API key for automatic updates. |
| `PACK_VERSION` | `latest` | With an API key: `latest` or a fixed version such as `1.6.6.0`. |
| `CF_SERVER_PACK_FILE_ID` | *(empty)* | Optional CurseForge file ID of a server pack zip. Wins over `PACK_VERSION`. |
| `PUID` / `PGID` | `99` / `100` | User and group the server runs as (Unraid: nobody/users). |
| `UMASK` | `0002` | Permission mask for new files. |
| `SERVER_PORT` | `25565` | Port inside the container. Only change it with host or custom IP networking. |

| Port / Volume | Purpose |
|---|---|
| `25565/tcp` | Minecraft |
| `/data` | World, mods, configs, logs. Mount a folder of your host here. |

## Quick start

**On Unraid, use the template** ([`templates/neotech-reborn.xml`](templates/neotech-reborn.xml),
or the Apps tab once it is listed there). A container created with
`docker run` cannot be changed with "Edit" in the Unraid web UI.

### docker run

Replace `/path/on/host/neotech-reborn` with a folder on your host (on Unraid
for example `/mnt/user/appdata/neotech-reborn`) and `YourName` with your
Minecraft name (several names: `Name1,Name2`).

```bash
docker run -d --name neotech-reborn \
  -p 25565:25565 \
  -v /path/on/host/neotech-reborn:/data \
  -e EULA=true \
  -e JVM_OPTS="-Xms10G -Xmx10G" \
  -e MOTD="My NeoTech Reborn Server" \
  -e MAX_PLAYERS=10 \
  -e OPS="YourName" \
  --stop-timeout 120 \
  --restart unless-stopped \
  ghcr.io/jonaxscript/neotech-reborn-server:latest
```

Optional API key: add `-e CF_API_KEY='your-key'` in single quotes, because
keys can contain `$`. The line breaks with `\` work in Linux shells (also the
Unraid terminal), not in Windows PowerShell.

### docker compose

```yaml
services:
  neotech-reborn:
    image: ghcr.io/jonaxscript/neotech-reborn-server:latest
    container_name: neotech-reborn
    ports:
      - "25565:25565"
    volumes:
      - /path/on/host/neotech-reborn:/data
    environment:
      EULA: "true"
      JVM_OPTS: "-Xms10G -Xmx10G"
      MOTD: "My NeoTech Reborn Server"
      MAX_PLAYERS: "10"
      OPS: "YourName"
      # CF_API_KEY: "your-key"   # optional; write every $ in the key as $$
    stop_grace_period: 2m
    restart: unless-stopped
```

The first start downloads about 1.7 GB and takes several minutes. The server
is ready when the log shows `Done (...)! For help, type "help"`.

## Console commands

```bash
docker exec neotech-reborn mc-cmd say Hello
docker exec neotech-reborn mc-cmd whitelist add SomePlayer
```

The server's answer appears in the container log. `docker stop` sends `stop`
to the server so it saves the world. Give it enough time (`--stop-timeout 120`).

## Updates

When a different server pack is selected, the container:

1. downloads and unpacks it,
2. deletes files that the previous pack version installed and the new one no
   longer has (old mod jars, old libraries),
3. copies the new files over, including `config/`, so config changes made by
   the pack author take effect.

These files are never overwritten: `server.properties`, `eula.txt`,
`ops.json`, `whitelist.json`, `banned-players.json`, `banned-ips.json`,
`usercache.json`, `server-icon.png`. Mods you added yourself stay. World data
is not touched; only the pack's own datapacks in `world/datapacks` are updated
(and put back after a world reset). Make a backup of `/data` before big
updates; some pack updates recommend a new world.

## For maintainers

- Raise `DEFAULT_SERVER_PACK_FILE_ID` in `scripts/pack-defaults.sh` when a new
  server pack is published, so users without an API key get it with the next
  image.
- GitHub Actions builds `linux/amd64` and `linux/arm64` images and pushes them
  to GHCR on every push to `main`, and once a month for base image updates.
  It also pushes to Docker Hub when the repository variable
  `DOCKERHUB_USERNAME` and the secret `DOCKERHUB_TOKEN` (a Docker Hub access
  token with Read & Write permission) are set.

## License

The container files (Dockerfile, scripts, template) are MIT licensed, see
[LICENSE](LICENSE). The modpack and its mods belong to their authors. This
project is not affiliated with the NeoTech Reborn author, CurseForge, Mojang or
Microsoft.
