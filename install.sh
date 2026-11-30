#!/usr/bin/env bash
# Instala o Scouter: extensão do GNOME no Linux, app de barra de menus no macOS.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

# O GNOME exige que a pasta instalada tenha o nome do uuid do metadata.json.
GNOME_UUID="scouter@otaviofachin"
GNOME_TARGET_DIR="$HOME/.local/share/gnome-shell/extensions/$GNOME_UUID"

MACOS_INSTALLED_APP="$HOME/Applications/Scouter.app"
MACOS_INSTALLED_EXECUTABLE="$MACOS_INSTALLED_APP/Contents/MacOS/Scouter"
MACOS_AGENT_LABEL="io.github.otaviofachin.scouter"
MACOS_AGENT_PLIST="$HOME/Library/LaunchAgents/$MACOS_AGENT_LABEL.plist"

enable_gnome_extension() {
    local enabled_extensions
    enabled_extensions="$(gsettings get org.gnome.shell enabled-extensions)"
    if [[ "$enabled_extensions" == *"'$GNOME_UUID'"* ]]; then
        return
    fi
    if [[ "$enabled_extensions" == "@as []" || "$enabled_extensions" == "[]" ]]; then
        gsettings set org.gnome.shell enabled-extensions "['$GNOME_UUID']"
    else
        gsettings set org.gnome.shell enabled-extensions "${enabled_extensions%]}, '$GNOME_UUID']"
    fi
}

install_on_gnome() {
    rm -rf "$GNOME_TARGET_DIR"
    mkdir -p "$GNOME_TARGET_DIR"
    cp -r "$REPO_DIR/gnome"/. "$GNOME_TARGET_DIR"/
    rm -rf "$GNOME_TARGET_DIR/tests"
    echo "Copiado para $GNOME_TARGET_DIR"

    enable_gnome_extension
    echo "Extensão marcada como ativa."

    if [[ "$(gsettings get org.gnome.shell disable-user-extensions)" == "true" ]]; then
        echo "Atenção: as extensões de usuário estão desligadas. Ligue no app Extensões."
    fi
    echo "Saia e entre na sessão para o GNOME carregar a extensão (no Wayland não dá para recarregar sem relogar)."
}

write_macos_launch_agent() {
    mkdir -p "$(dirname "$MACOS_AGENT_PLIST")"
    cat > "$MACOS_AGENT_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key><string>$MACOS_AGENT_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>$MACOS_INSTALLED_EXECUTABLE</string>
    </array>
    <key>RunAtLoad</key><true/>
    <key>ProcessType</key><string>Interactive</string>
</dict>
</plist>
PLIST
}

install_on_macos() {
    # xcrun sem as Command Line Tools abre o instalador da Apple, entao a checagem usa o xcode-select.
    if ! xcode-select -p >/dev/null 2>&1; then
        echo "O Scouter é compilado nesta máquina e precisa das Xcode Command Line Tools."
        echo "Instale com: xcode-select --install   e rode ./install.sh de novo."
        exit 1
    fi

    "$REPO_DIR/macos/build.sh"

    launchctl bootout "gui/$(id -u)/$MACOS_AGENT_LABEL" 2>/dev/null || true
    pkill -f "$MACOS_INSTALLED_EXECUTABLE" 2>/dev/null || true
    rm -rf "$MACOS_INSTALLED_APP"
    mkdir -p "$(dirname "$MACOS_INSTALLED_APP")"
    cp -R "$REPO_DIR/macos/build/Scouter.app" "$MACOS_INSTALLED_APP"
    echo "Copiado para $MACOS_INSTALLED_APP"

    write_macos_launch_agent
    launchctl bootstrap "gui/$(id -u)" "$MACOS_AGENT_PLIST"
    echo "Pronto: o ícone está na barra de menus e abre sozinho a cada login."
    echo "Se fechar pelo \"Sair do Scouter\", abra de novo com: open \"$MACOS_INSTALLED_APP\""
}

case "$(uname -s)" in
    Darwin) install_on_macos ;;
    Linux) install_on_gnome ;;
    *) echo "Sistema não suportado: $(uname -s). O Scouter roda no GNOME (Linux) e no macOS." >&2; exit 1 ;;
esac
