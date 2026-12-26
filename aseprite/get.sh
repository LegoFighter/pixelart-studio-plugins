# Loads from pixelart.studio what client.lua asks for (Linux and macOS): a list for curl comes in through the standard
# input, so that the key stands on no command line. curl then works on in the background, and Aseprite does not wait.

umask 077 # (what comes back is nobody else's to read, and one answer holds the key)
unset LD_LIBRARY_PATH LD_PRELOAD # (a game launcher sets its own libraries, and the system's curl fails with them)

list=$(cat)
command -v curl >/dev/null || exit 9
printf '%s' "$list" | curl -q -K - >/dev/null 2>&1 &
