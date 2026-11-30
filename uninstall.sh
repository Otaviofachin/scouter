#!/usr/bin/env bash
# Remove o Scouter: extensão do GNOME no Linux, app de barra de menus no macOS.
set -euo pipefail

GNOME_UUID="scouter@otaviofachin"
GNOME_TARGET_DIR="$HOME/.local/share/gnome-shell/extensions/$GNOME_UUID"

MACOS_INSTALLED_APP="$HOME/Applications/Scouter.app"
MACOS_AGENT_LABEL="io.github.otaviofachin.scouter"
MACOS_AGENT_PLIST="$HOME/Library/LaunchAgents/$MACOS_AGENT_LABEL.plist"

uninstall_from_gnome() {
    local enabled_extensions remaining_extensions
    enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions)"
    if [[ "$enabled_extensions" == *"'$GNOME_UUID'"* ]]; then
        remaining_extensions="$(sed -e "s/, '$GNOME_UUID'//" -e "s/'$GNOME_UUID', //" -e "s/'$GNOME_UUID'//" <<< "$enabled_extensions")"
        gsettings set org.gnome.shell enabled-extensions "$remaining_extensions"
    fi

    rm -rf "$GNOME_TARGET_DIR"
    echo "Scouter removido. Saia e entre na sessão para o ícone sumir de vez."
}

uninstall_from_macos() {
    launchctl bootout "gui/$(id -u)/$MACOS_AGENT_LABEL" 2>/dev/null || true
    pkill -f "$MACOS_INSTALLED_APP/Contents/MacOS/Scouter" 2>/dev/null || true
    rm -f "$MACOS_AGENT_PLIST"
    rm -rf "$MACOS_INSTALLED_APP"
    echo "Scouter removido."
}

case "$(uname -s)" in
    Darwin) uninstall_from_macos ;;
    Linux) uninstall_from_gnome ;;
    *) echo "Sistema não suportado: $(uname -s). O Scouter roda no GNOME (Linux) e no macOS." >&2; exit 1 ;;
esac
