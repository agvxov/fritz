#!/usr/bin/env python3
import os
import fritz

# NOTE:
# This is an example to how to to run the minecraft bridge
# You will likely need to change some variables
# As is, you MUST copy it to "../../"

# Fritz looks for handlers in $PATH
from pathlib import Path
from os import environ, pathsep
run_script_path = Path(__file__).resolve().parent
environ["PATH"] += pathsep + str(run_script_path / "arsenal/minecraft-bridge")

# Configure module
# Your server installation, used for finding your log file
os.environ["MC_SERVER_DIR"]    = "/home/anon/Master/v/minecraft/srv"
# Alternatively give the full path and avoid heuristics
#os.environ["MC_LOG_PATH"]      = "/home/anon/Master/v/minecraft/srv/logs/latest.log"
# Where your server is running
# If your server is not running on localhost, you will have to mount the file over ssh o algo
os.environ["MC_RCON_HOST"]     = "127.0.0.1"
# RCON is the Minecraft server debug interface
# You must enable it in server.properties (enable-rcon=true)
# 25575 is the default port, but can also be configured
os.environ["MC_RCON_PORT"]     = "25575"
# Dont forget to set your password (rcon.password=YOUR-PASSWORD)
os.environ["MC_RCON_PASSWORD"] = "YOUR-PASSWORD"
# Only one channel is bridged, regardless of how many is joined
os.environ["MC_IRC_CHANNEL"]   = "#fritz"

# chan_msg: IRC  -> game (RCON tellraw)
# poll:     game -> IRC (server log tail), every second
fritz.add_arm("minecraft-bridge.pl", ["chan_msg"], poll_interval=1)

fritz.Fritz(
    "127.0.0.1",        # server address
    "minecraft-bridge", # bot username
    ["#fritz"],         # channels to join
    port=6667,
    is_ssl=False,
)
