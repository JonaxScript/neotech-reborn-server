# shellcheck shell=bash disable=SC2034  # sourced by entrypoint.sh
# Values for the NeoTech Reborn modpack on CurseForge.
# https://www.curseforge.com/minecraft/modpacks/neotech-reborn

# CurseForge project ID of the modpack.
CF_PROJECT_ID="${CF_PROJECT_ID:-1118358}"

# Built-in fallback server pack, used only when neither CF_API_KEY nor
# CF_SERVER_PACK_FILE_ID is set. Raise it when a newer server pack is published:
# containers without an API key then update to it when they pull the new image.
# (Server pack file ID, not the ID of the client pack zip.)
DEFAULT_SERVER_PACK_FILE_ID="10281070"
DEFAULT_SERVER_PACK_LABEL="NeoTech Reborn Server 1.6.6.0"
