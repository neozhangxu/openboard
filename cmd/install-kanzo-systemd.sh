#!/usr/bin/env bash

set -euo pipefail

UNIT_NAME="kanzo.service"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
UNIT_PATH="$UNIT_DIR/$UNIT_NAME"
INSTALL_DIR="${KANZO_BIN_DIR:-$HOME/.local/bin}"
INSTALL_PATH="$INSTALL_DIR/kanzo"
DATA_DIR="${KANZO_HOME:-$HOME/kanzo}"
PORT="${KANZO_PORT:-4242}"

usage() {
    cat <<'EOF'
Usage:
  /cmd/install-kanzo-systemd.sh install [--linger]
  /cmd/install-kanzo-systemd.sh uninstall
  /cmd/install-kanzo-systemd.sh start
  /cmd/install-kanzo-systemd.sh stop
  /cmd/install-kanzo-systemd.sh restart
  /cmd/install-kanzo-systemd.sh status

Environment:
  KANZO_HOME     Data directory (default: ~/kanzo)
  KANZO_PORT     Port (default: 4242)
  KANZO_BIN_DIR  Installation directory (default: ~/.local/bin)
EOF
}

require_systemd() {
    command -v systemctl >/dev/null 2>&1 || {
        echo "Error: systemctl is not installed." >&2
        exit 1
    }
}

ensure_rust() {
    if command -v rustc >/dev/null 2>&1 && command -v cargo >/dev/null 2>&1; then
        return
    fi

    if [ -f "$HOME/.cargo/env" ]; then
        # shellcheck disable=SC1091
        source "$HOME/.cargo/env"
    fi

    if ! command -v cargo >/dev/null 2>&1; then
        if ! command -v curl >/dev/null 2>&1; then
            echo "Error: curl is required to install Rust." >&2
            exit 1
        fi

        echo "Rust is not installed. Installing Rust via rustup..."
        curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
        # shellcheck disable=SC1091
        source "$HOME/.cargo/env"
    fi
}

systemd_quote() {
    local value="$1"
    value="${value//\\/\\\\}"
    value="${value//\"/\\\"}"
    value="${value//%/%%}"
    printf '"%s"' "$value"
}

install_service() {
    require_systemd
    ensure_rust

    local project_dir
    project_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

    echo "Building Kanzo..."
    (
        cd "$project_dir"
        cargo build --release
    )

    mkdir -p "$INSTALL_DIR" "$UNIT_DIR"
    install -m 0755 "$project_dir/target/release/kanzo" "$INSTALL_PATH"
    mkdir -p "$DATA_DIR"

    local exec_path data_path
    exec_path="$(systemd_quote "$INSTALL_PATH")"
    data_path="$(systemd_quote "$DATA_DIR")"

    cat >"$UNIT_PATH" <<EOF
[Unit]
Description=Kanzo board
After=network.target

[Service]
Type=simple
ExecStart=$exec_path --no-open --home $data_path --port $PORT
Restart=on-failure
RestartSec=3

[Install]
WantedBy=default.target
EOF

    systemctl --user daemon-reload
    systemctl --user enable "$UNIT_NAME"
    systemctl --user restart "$UNIT_NAME"

    if [ "${1:-}" = "--linger" ]; then
        if command -v loginctl >/dev/null 2>&1; then
            echo "Enabling boot-time startup without interactive login..."
            loginctl enable-linger "$USER"
        else
            echo "Warning: loginctl is unavailable; --linger was ignored." >&2
        fi
    fi

    echo "Kanzo is running as a systemd user service."
    echo "Board: http://localhost:$PORT"
    echo "Logs:  journalctl --user -u $UNIT_NAME"
}

uninstall_service() {
    require_systemd
    systemctl --user disable --now "$UNIT_NAME" 2>/dev/null || true
    rm -f "$UNIT_PATH"
    systemctl --user daemon-reload
    echo "Removed $UNIT_PATH"
}

case "${1:-install}" in
    install)
        install_service "${2:-}"
        ;;
    uninstall)
        uninstall_service
        ;;
    start)
        require_systemd
        systemctl --user start "$UNIT_NAME"
        ;;
    stop)
        require_systemd
        systemctl --user stop "$UNIT_NAME"
        ;;
    restart)
        require_systemd
        systemctl --user restart "$UNIT_NAME"
        ;;
    status)
        require_systemd
        systemctl --user status "$UNIT_NAME" --no-pager
        ;;
    help|-h|--help)
        usage
        ;;
    *)
        usage >&2
        exit 2
        ;;
esac
