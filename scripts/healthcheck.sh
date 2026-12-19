#!/usr/bin/env bash
# Healthy as soon as the Minecraft server accepts connections on its port.
timeout 5 bash -c "exec 3<>/dev/tcp/127.0.0.1/${SERVER_PORT:-25565}" 2>/dev/null || exit 1
exit 0
