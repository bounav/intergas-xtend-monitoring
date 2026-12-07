from urllib.parse import urlsplit


MQTT_CONFIG_PATH = "/etc/xtend/mqtt.env"


def load_mqtt_settings() -> tuple[str, int, str | None, str | None]:
    config = {
        "MQTT_REMOTE": "false",
        "MQTT_ENDPOINT": "127.0.0.1:1883",
        "MQTT_USERNAME": "",
        "MQTT_PASSWORD": "",
    }

    with open(MQTT_CONFIG_PATH, "r", encoding="utf-8") as file:
        for line in file:
            line = line.rstrip("\r\n")
            if not line.strip() or line.lstrip().startswith("#"):
                continue
            key, separator, value = line.partition("=")
            if not separator or key not in config:
                raise ValueError(f"Invalid MQTT setting: {line.partition('=')[0]}")
            config[key] = value

    remote = config["MQTT_REMOTE"].lower()
    if remote not in ("true", "false"):
        raise ValueError("MQTT_REMOTE must be 'true' or 'false'")

    if remote == "false":
        return "127.0.0.1", 1883, None, None

    endpoint = config["MQTT_ENDPOINT"]
    try:
        parsed_endpoint = urlsplit(f"//{endpoint}")
        host = parsed_endpoint.hostname
        port = parsed_endpoint.port
    except ValueError as exc:
        raise ValueError("MQTT_ENDPOINT must be in host:port format") from exc

    if (
        not host
        or port is None
        or not 1 <= port <= 65535
        or parsed_endpoint.path
        or parsed_endpoint.query
        or parsed_endpoint.fragment
        or parsed_endpoint.username
        or parsed_endpoint.password
    ):
        raise ValueError("MQTT_ENDPOINT must be in host:port format")

    username = config["MQTT_USERNAME"] or None
    password = config["MQTT_PASSWORD"] or None
    return host, port, username, password
