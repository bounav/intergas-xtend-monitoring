#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SETTINGS_FILE="$SCRIPT_DIR/settings.env"
ONLY_FILE="all"
DO_UPDATE="false"
DO_UPGRADE="false"

# Parse command-line options.
usage() {
    printf 'Usage: %s [--only FILE] [--update] [--upgrade] [ssh-host [xtend-connection-uuid]]\n' "$0" >&2
}

while (($#)); do
    case "$1" in
        --only)
            if (($# < 2)); then
                usage
                exit 2
            fi
            ONLY_FILE="$2"
            shift 2
            ;;
        --upgrade)
            DO_UPGRADE="true"
            shift
            ;;
        --update)
            DO_UPDATE="true"
            shift
            ;;
        *)
            break
            ;;
    esac
done

HOST="${1:-xtendpi}"
TARGET_UUID="${2:-}"

if (($# > 2)); then
    usage
    exit 2
fi

if [[ ("$DO_UPDATE" == "true" || "$DO_UPGRADE" == "true") && "$ONLY_FILE" != "all" ]]; then
    printf '%s\n' '--update and --upgrade can only be used with a full deployment (without --only).' >&2
    exit 2
fi

# Load and validate local deployment, MQTT, and ePaper settings.
MQTT_REMOTE="false"
MQTT_ENDPOINT="127.0.0.1:1883"
MQTT_USERNAME=""
MQTT_PASSWORD=""
EPAPER_REFRESH_INTERVAL="30"
SETTINGS_UUID=""
declare -A SETTING_COUNTS=()

if [[ -f "$SETTINGS_FILE" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
        [[ ! "$line" =~ [^[:space:]] ]] && continue
        [[ "$line" =~ ^[[:space:]]*# ]] && continue

        if [[ "$line" != *=* ]]; then
            printf 'Malformed setting in %s: expected KEY=VALUE.\n' "$SETTINGS_FILE" >&2
            exit 1
        fi

        key="${line%%=*}"
        value="${line#*=}"
        case "$key" in
            XTEND_CONNECTION_UUID|MQTT_REMOTE|MQTT_ENDPOINT|MQTT_USERNAME|MQTT_PASSWORD|EPAPER_REFRESH_INTERVAL)
                SETTING_COUNTS["$key"]=$(( ${SETTING_COUNTS["$key"]:-0} + 1 ))
                if ((SETTING_COUNTS["$key"] > 1)); then
                    printf 'Duplicate %s entry in %s.\n' "$key" "$SETTINGS_FILE" >&2
                    exit 1
                fi
                ;;
            *)
                printf 'Unsupported setting in %s: %s\n' "$SETTINGS_FILE" "$key" >&2
                exit 1
                ;;
        esac

        case "$key" in
            XTEND_CONNECTION_UUID) SETTINGS_UUID="$value" ;;
            MQTT_REMOTE) MQTT_REMOTE="${value,,}" ;;
            MQTT_ENDPOINT) MQTT_ENDPOINT="$value" ;;
            MQTT_USERNAME) MQTT_USERNAME="$value" ;;
            MQTT_PASSWORD) MQTT_PASSWORD="$value" ;;
            EPAPER_REFRESH_INTERVAL) EPAPER_REFRESH_INTERVAL="$value" ;;
        esac
    done < "$SETTINGS_FILE"
fi

if [[ -z "$TARGET_UUID" ]]; then
    TARGET_UUID="$SETTINGS_UUID"
fi

if [[ "$MQTT_REMOTE" != "true" && "$MQTT_REMOTE" != "false" ]]; then
    printf 'MQTT_REMOTE in %s must be true or false.\n' "$SETTINGS_FILE" >&2
    exit 1
fi

if [[ ! "$EPAPER_REFRESH_INTERVAL" =~ ^[0-9]+$ ]] || ((10#$EPAPER_REFRESH_INTERVAL < 1)); then
    printf 'EPAPER_REFRESH_INTERVAL in %s must be a positive number of seconds.\n' "$SETTINGS_FILE" >&2
    exit 1
fi

if [[ "$MQTT_REMOTE" == "true" ]]; then
    if [[ ! "$MQTT_ENDPOINT" =~ ^[[:alnum:]][[:alnum:].-]*:[0-9]{1,5}$ ]]; then
        printf 'MQTT_ENDPOINT in %s must be hostname-or-ip:port when MQTT_REMOTE=true.\n' "$SETTINGS_FILE" >&2
        exit 1
    fi
    MQTT_PORT="${MQTT_ENDPOINT##*:}"
    if ((10#$MQTT_PORT < 1 || 10#$MQTT_PORT > 65535)); then
        printf 'MQTT_ENDPOINT port must be between 1 and 65535.\n' >&2
        exit 1
    fi
fi

# Select deployment files and check local prerequisites.
case "$ONLY_FILE" in
    all)
        SELECTED_FILES=(
            "mqtt_config.py"
            "xtend_poller.py"
            "epaper_dashboard.py"
            "fields.json"
            "systemd/wifi-poller.service"
            "systemd/epaper-display.service"
            "NetworkManager/99-wifi-poller"
        )
        ;;
    xtend_poller.py)
        SELECTED_FILES=("mqtt_config.py" "xtend_poller.py")
        ;;
    epaper_dashboard.py)
        SELECTED_FILES=("mqtt_config.py" "epaper_dashboard.py" "systemd/epaper-display.service")
        ;;
    mqtt_config.py|fields.json|systemd/wifi-poller.service|systemd/epaper-display.service|NetworkManager/99-wifi-poller)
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

# Resolve and validate the target Xtend Wi-Fi connection.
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

# Prepare temporary deployment files and cleanup.
REMOTE_STAGE=""
DISPATCHER_FILE=""
REMOTE_INSTALL_FILE="$(mktemp)"
MQTT_CONFIG_FILE="$(mktemp)"
chmod 600 "$MQTT_CONFIG_FILE"
printf 'MQTT_REMOTE=%s\nMQTT_ENDPOINT=%s\nMQTT_USERNAME=%s\nMQTT_PASSWORD=%s\n' \
    "$MQTT_REMOTE" "$MQTT_ENDPOINT" "$MQTT_USERNAME" "$MQTT_PASSWORD" > "$MQTT_CONFIG_FILE"
EPAPER_CONFIG_FILE="$(mktemp)"
printf 'EPAPER_REFRESH_INTERVAL=%s\n' "$EPAPER_REFRESH_INTERVAL" > "$EPAPER_CONFIG_FILE"

cleanup() {
    rm -f -- "$REMOTE_INSTALL_FILE" "$MQTT_CONFIG_FILE" "$EPAPER_CONFIG_FILE"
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

# Build the remote installer script.
cat > "$REMOTE_INSTALL_FILE" <<'REMOTE'
#!/usr/bin/env bash
set -euo pipefail

stage="$1"
target_uuid="$2"
service_user="$3"
deploy_file="$4"
mqtt_remote="$5"
do_upgrade="$6"
do_update="$7"

# Install packages for full deployments.
if [[ "$deploy_file" == "all" ]]; then
    if [[ "$do_update" == "true" || "$do_upgrade" == "true" ]]; then
        apt-get update
    fi
    if [[ "$do_upgrade" == "true" ]]; then
        DEBIAN_FRONTEND=noninteractive apt-get upgrade -y
    fi
    packages=(
        python3
        python3-gpiozero
        python3-lgpio
        python3-numpy
        python3-paho-mqtt
        python3-pil
        python3-requests
        python3-smbus
        python3-spidev
    )
    if [[ "$mqtt_remote" == "false" ]]; then
        packages+=(mosquitto mosquitto-clients)
    fi
    DEBIAN_FRONTEND=noninteractive apt-get install -y "${packages[@]}"
fi

# Install protected runtime configuration.
install -d -o root -g root -m 755 /etc/xtend
install -d -o root -g root -m 755 /etc/NetworkManager/dispatcher.d
install -o "$service_user" -g root -m 600 "$stage/mqtt.env" /etc/xtend/mqtt.env
install -o root -g root -m 644 "$stage/epaper.env" /etc/xtend/epaper.env

install_service() {
    sed "s/@SERVICE_USER@/$service_user/g" "$stage/wifi-poller.service" \
        > "$stage/wifi-poller.service.installed"
    install -o root -g root -m 644 "$stage/wifi-poller.service.installed" \
        /etc/systemd/system/wifi-poller.service
}

install_epaper_service() {
    sed "s/@SERVICE_USER@/$service_user/g" "$stage/epaper-display.service" \
        > "$stage/epaper-display.service.installed"
    install -o root -g root -m 644 "$stage/epaper-display.service.installed" \
        /etc/systemd/system/epaper-display.service
}

# Install the selected project files.
case "$deploy_file" in
    all)
        install -o root -g root -m 644 "$stage/mqtt_config.py" /usr/local/bin/mqtt_config.py
        install -o root -g root -m 755 "$stage/xtend_poller.py" /usr/local/bin/xtend_poller.py
        install -o root -g root -m 755 "$stage/epaper_dashboard.py" /usr/local/bin/epaper_dashboard.py
        install -o root -g root -m 644 "$stage/fields.json" /etc/xtend/fields.json
        install_service
        install_epaper_service
        install -o root -g root -m 755 "$stage/99-wifi-poller" \
            /etc/NetworkManager/dispatcher.d/99-wifi-poller
        systemctl daemon-reload
        systemctl enable epaper-display.service
        if [[ "$mqtt_remote" == "false" ]]; then
            systemctl enable --now mosquitto
        fi
        ;;
    xtend_poller.py)
        install -o root -g root -m 644 "$stage/mqtt_config.py" /usr/local/bin/mqtt_config.py
        install -o root -g root -m 755 "$stage/xtend_poller.py" /usr/local/bin/xtend_poller.py
        ;;
    mqtt_config.py)
        install -o root -g root -m 644 "$stage/mqtt_config.py" /usr/local/bin/mqtt_config.py
        ;;
    epaper_dashboard.py)
        install -o root -g root -m 644 "$stage/mqtt_config.py" /usr/local/bin/mqtt_config.py
        install -o root -g root -m 755 "$stage/epaper_dashboard.py" /usr/local/bin/epaper_dashboard.py
        install_epaper_service
        systemctl daemon-reload
        systemctl enable epaper-display.service
        ;;
    fields.json)
        install -o root -g root -m 644 "$stage/fields.json" /etc/xtend/fields.json
        ;;
    systemd/wifi-poller.service)
        install_service
        systemctl daemon-reload
        ;;
    systemd/epaper-display.service)
        install_epaper_service
        systemctl daemon-reload
        systemctl enable epaper-display.service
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

if [[ "$deploy_file" == "all" || "$deploy_file" == "epaper_dashboard.py" || \
    "$deploy_file" == "systemd/epaper-display.service" || "$deploy_file" == "mqtt_config.py" ]]; then
    systemctl restart epaper-display.service
elif [[ "$deploy_file" == "xtend_poller.py" && -f /etc/systemd/system/epaper-display.service ]]; then
    systemctl restart epaper-display.service
fi

printf 'Deployment of %s complete.\n' "$deploy_file"
REMOTE

# Copy deployment artifacts to the Pi and run the remote installer.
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
scp "$MQTT_CONFIG_FILE" "$HOST:$REMOTE_STAGE/mqtt.env"
scp "$EPAPER_CONFIG_FILE" "$HOST:$REMOTE_STAGE/epaper.env"
scp "$REMOTE_INSTALL_FILE" "$HOST:$REMOTE_STAGE/install-remote.sh"

printf 'Deploying %s to %s for Xtend connection %s (MQTT_REMOTE=%s; sudo may prompt)...\n' \
    "$ONLY_FILE" "$HOST" "$TARGET_UUID" "$MQTT_REMOTE"
ssh -t "$HOST" "sudo bash '$REMOTE_STAGE/install-remote.sh' '$REMOTE_STAGE' '$TARGET_UUID' '$SERVICE_USER' '$ONLY_FILE' '$MQTT_REMOTE' '$DO_UPGRADE' '$DO_UPDATE'"
