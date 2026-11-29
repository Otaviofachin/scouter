#!/usr/bin/env bash
set -euo pipefail

UUID="scouter@otaviofachin"
SOURCE_DIR="$(cd "$(dirname "$0")" && pwd)/$UUID"
TARGET_DIR="$HOME/.local/share/gnome-shell/extensions/$UUID"

rm -rf "$TARGET_DIR"
mkdir -p "$TARGET_DIR"
cp -r "$SOURCE_DIR"/. "$TARGET_DIR"/
echo "Copiado para $TARGET_DIR"

enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions)"
if [[ "$enabled_extensions" != *"'$UUID'"* ]]; then
    if [[ "$enabled_extensions" == "@as []" || "$enabled_extensions" == "[]" ]]; then
        gsettings set org.gnome.shell enabled-extensions "['$UUID']"
    else
        gsettings set org.gnome.shell enabled-extensions "${enabled_extensions%]}, '$UUID']"
    fi
fi
echo "Extensão marcada como ativa."

if [[ "$(gsettings get org.gnome.shell disable-user-extensions)" == "true" ]]; then
    echo "Atenção: as extensões de usuário estão desligadas. Ligue no app Extensões."
fi

echo "Saia e entre na sessão para o GNOME carregar a extensão (no Wayland não dá para recarregar sem relogar)."
