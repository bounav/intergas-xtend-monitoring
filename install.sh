#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SETTINGS_FILE="$SCRIPT_DIR/settings.env"
ONLY_FILE="all"

usage() {
    printf 'Usage: %s [--only FILE] [ssh-host [xtend-connection-uuid]]\n' "$0" >&2
}

if [[ "${1:-}" == "--only" ]]; then
    if (($# < 2)); then
        usage
        exit 2
    fi
    ONLY_FILE="$2"
    shift 2
fi

HOST="${1:-xtendpi}"
TARGET_UUID="${2:-}"

if (($# > 2)); then
    usage
    exit 2
fi

case "$ONLY_FILE" in
    all)
        SELECTED_FILES=(
            "xtend_poller.py"
            "fields.json"
            "systemd/wifi-poller.service"
            "NetworkManager/99-wifi-poller"
        )
        ;;
    xtend_poller.py|fields.json|systemd/wifi-poller.service|NetworkManager/99-wifi-poller)
        SELECTED_FILES=("$ONLY_FILE")
        ;;
    *)
        printf 'Unsupported deployment file: %s\n' "$ONLY_FILE" >&2
        usage
        exit 2
        ;;
esac

for command in ssh scp sed; do
    if ! command -v "$command" >/dev/null 2>&1; then
        printf 'Required command not found: %s\n' "$command" >&2
        exit 1
    fi
done

for file in "${SELECTED_FILES[@]}"; do
    file="$SCRIPT_DIR/$file"
    if [[ ! -f "$file" ]]; then
        printf 'Required deployment file not found: %s\n' "$file" >&2
        exit 1
    fi
done

if [[ -z "$TARGET_UUID" && -f "$SETTINGS_FILE" ]]; then
    settings_uuid=""
    settings_uuid_count=0

    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ "$line" =~ ^[[:space:]]*(#.*)?$ ]] && continue
        if [[ "$line" =~ ^XTEND_CONNECTION_UUID=([[:xdigit:]-]+)$ ]]; then
            settings_uuid="${BASH_REMATCH[1]}"
            settings_uuid_count=$((settings_uuid_count + 1))
        else
            printf 'Unsupported or malformed settings line in %s\n' "$SETTINGS_FILE" >&2
            exit 1
        fi
    done < "$SETTINGS_FILE"

    if [[ "$settings_uuid_count" -ne 1 ]]; then
        printf '%s must contain exactly one XTEND_CONNECTION_UUID entry.\n' "$SETTINGS_FILE" >&2
        exit 1
    fi
    TARGET_UUID="$settings_uuid"
fi

if [[ -z "$TARGET_UUID" ]]; then
    if ! TARGET_UUID="$(ssh "$HOST" 'bash -s' <<'REMOTE'
set -eu

if ! command -v nmcli >/dev/null 2>&1; then
    echo "nmcli was not found on the Raspberry Pi." >&2
    exit 1
fi

matches="$(nmcli -t --escape no -f UUID,NAME connection show |
    awk -F: 'tolower($2) ~ /xtend/ { print $1 }')"
count="$(printf '%s\n' "$matches" | awk 'NF { n++ } END { print n + 0 }')"

if [ "$count" -ne 1 ]; then
    echo "Expected exactly one saved NetworkManager connection with 'Xtend' in its name." >&2
    echo "Use: bash ./install.sh <ssh-host> <connection-uuid>" >&2
    nmcli -f UUID,NAME connection show >&2
    exit 1
fi

printf '%s\n' "$matches"
REMOTE
    )"; then
        printf 'Could not determine the Xtend Wi-Fi connection UUID.\n' >&2
        exit 1
    fi
fi

if [[ ! "$TARGET_UUID" =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]]; then
    printf 'Invalid NetworkManager connection UUID: %s\n' "$TARGET_UUID" >&2
    usage
    exit 2
fi

if [[ "$TARGET_UUID" == "00000000-0000-0000-0000-000000000000" ]]; then
    printf 'Replace the all-zero example with the actual wlan0 connection UUID.\n' >&2
    exit 1
fi

SERVICE_USER="$(ssh "$HOST" 'id -un')"
if [[ ! "$SERVICE_USER" =~ ^[a-zA-Z_][a-zA-Z0-9_-]*\$?$ ]]; then
    printf 'Unexpected SSH username for systemd service: %s\n' "$SERVICE_USER" >&2
    exit 1
fi

REMOTE_STAGE=""
DISPATCHER_FILE=""
REMOTE_INSTALL_FILE="$(mktemp)"

cleanup() {
    rm -f -- "$REMOTE_INSTALL_FILE"
    if [[ -n "$DISPATCHER_FILE" ]]; then
        rm -f -- "$DISPATCHER_FILE"
    fi
    if [[ -n "$REMOTE_STAGE" ]]; then
        ssh "$HOST" "rm -rf -- '$REMOTE_STAGE'" >/dev/null 2>&1 || true
    fi
}
trap cleanup EXIT

REMOTE_STAGE="$(ssh "$HOST" 'mktemp -d /tmp/xtend-deploy.XXXXXX')"
if [[ ! "$REMOTE_STAGE" =~ ^/tmp/xtend-deploy\.[[:alnum:]]+$ ]]; then
    printf 'Unexpected remote staging directory: %s\n' "$REMOTE_STAGE" >&2
    exit 1
fi

if [[ "$ONLY_FILE" == "all" || "$ONLY_FILE" == "NetworkManager/99-wifi-poller" ]]; then
    DISPATCHER_FILE="$(mktemp)"
    sed "s/@XTEND_CONNECTION_UUID@/$TARGET_UUID/g" \
        "$SCRIPT_DIR/NetworkManager/99-wifi-poller" > "$DISPATCHER_FILE"
fi

cat > "$REMOTE_INSTALL_FILE" <<'REMOTE'
#!/usr/bin/env bash
set -euo pipefail

stage="$1"
target_uuid="$2"
service_user="$3"
deploy_file="$4"

if [[ "$deploy_file" == "all" ]]; then
    apt-get update
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        mosquitto mosquitto-clients python3 python3-paho-mqtt python3-requests
fi

install -d -o root -g root -m 755 /etc/xtend
install -d -o root -g root -m 755 /etc/NetworkManager/dispatcher.d

install_service() {
    sed "s/@SERVICE_USER@/$service_user/g" "$stage/wifi-poller.service" \
        > "$stage/wifi-poller.service.installed"
    install -o root -g root -m 644 "$stage/wifi-poller.service.installed" \
        /etc/systemd/system/wifi-poller.service
}

case "$deploy_file" in
    all)
        install -o root -g root -m 755 "$stage/xtend_poller.py" /usr/local/bin/xtend_poller.py
        install -o root -g root -m 644 "$stage/fields.json" /etc/xtend/fields.json
        install_service
        install -o root -g root -m 755 "$stage/99-wifi-poller" \
            /etc/NetworkManager/dispatcher.d/99-wifi-poller
        systemctl daemon-reload
        systemctl enable --now mosquitto
        ;;
    xtend_poller.py)
        install -o root -g root -m 755 "$stage/xtend_poller.py" /usr/local/bin/xtend_poller.py
        ;;
    fields.json)
        install -o root -g root -m 644 "$stage/fields.json" /etc/xtend/fields.json
        ;;
    systemd/wifi-poller.service)
        install_service
        systemctl daemon-reload
        ;;
    NetworkManager/99-wifi-poller)
        install -o root -g root -m 755 "$stage/99-wifi-poller" \
            /etc/NetworkManager/dispatcher.d/99-wifi-poller
        ;;
    *)
        echo "Unsupported deployment selection: $deploy_file" >&2
        exit 2
        ;;
esac

if nmcli -g GENERAL.CON-UUID device show wlan0 | grep -Fxq "$target_uuid"; then
    /usr/sbin/ip -4 route replace 10.20.30.0/24 dev wlan0
    systemctl restart wifi-poller.service
else
    systemctl stop wifi-poller.service
fi

printf 'Deployment of %s complete.\n' "$deploy_file"
REMOTE

for file in "${SELECTED_FILES[@]}"; do
    case "$file" in
        NetworkManager/99-wifi-poller)
            scp "$DISPATCHER_FILE" "$HOST:$REMOTE_STAGE/99-wifi-poller"
            ;;
        *)
            scp "$SCRIPT_DIR/$file" "$HOST:$REMOTE_STAGE/$(basename "$file")"
            ;;
    esac
done
scp "$REMOTE_INSTALL_FILE" "$HOST:$REMOTE_STAGE/install-remote.sh"

printf 'Deploying %s to %s for Xtend connection %s (sudo may prompt)...\n' \
    "$ONLY_FILE" "$HOST" "$TARGET_UUID"
ssh -t "$HOST" "sudo bash '$REMOTE_STAGE/install-remote.sh' '$REMOTE_STAGE' '$TARGET_UUID' '$SERVICE_USER' '$ONLY_FILE'"
