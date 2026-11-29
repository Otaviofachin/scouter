#!/usr/bin/env bash
set -euo pipefail

UUID="scouter@otaviofachin"
TARGET_DIR="$HOME/.local/share/gnome-shell/extensions/$UUID"

enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions)"
if [[ "$enabled_extensions" == *"'$UUID'"* ]]; then
    remaining_extensions="$(sed -e "s/, '$UUID'//" -e "s/'$UUID', //" -e "s/'$UUID'//" <<< "$enabled_extensions")"
    gsettings set org.gnome.shell enabled-extensions "$remaining_extensions"
fi

rm -rf "$TARGET_DIR"
echo "scouter removido. Saia e entre na sessão para o ícone sumir de vez."
