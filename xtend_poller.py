#!/usr/bin/env python3
import json
import sys
import time

import requests
import paho.mqtt.client as mqtt

from mqtt_config import load_mqtt_settings

CONFIG_PATH = "/etc/xtend/fields.json"
MQTT_TOPIC = "xtend/telemetry"
POLL_INTERVAL = 5


def decode_payload(raw_stats: dict, field_defs: dict, sentinel: int) -> dict:
    decoded = {"timestamp": int(time.time())}

    for hex_key, meta in field_defs.items():
        if hex_key not in raw_stats:
            continue

        val = raw_stats[hex_key]
        name = meta["key_name"]
        ftype = meta["type"]

        # Handle sentinel (unconnected sensor)
        if val == sentinel and ftype in ("float", "int"):
            decoded[name] = None
            continue

        if ftype == "float":
            # Avoid floating point drift (e.g. 20.170000000000002)
            decimals = len(str(meta["factor"]).split(".")[1])
            decoded[name] = round(val * meta["factor"], decimals)
        elif ftype == "int":
            decoded[name] = int(val * meta["factor"])
        elif ftype == "enum":
            decoded[name] = meta.get("enum_values", {}).get(str(val), f"UNKNOWN_{val}")
        elif ftype == "bitmask":
            bits = meta.get("bits", {})
            decoded[name] = {
                bit_name: bool((val >> int(bit_idx)) & 1)
                for bit_idx, bit_name in bits.items()
            }
        elif ftype == "code":
            prefix = meta.get("prefix", "")
            decoded[name] = f"{prefix}{val:03d}"
        else:
            decoded[name] = val

    return decoded

def authenticate(session: requests.Session, meta: dict):
    resp = session.post(
        f"{meta['base_url']}{meta['auth_endpoint']}",
        json=meta["auth_payload"],
        timeout=4,
    )
    resp.raise_for_status()
    if "auth" not in session.cookies:
        raise RuntimeError("No auth cookie returned")

def main():
    with open(CONFIG_PATH, "r", encoding="utf-8") as f:
        config = json.load(f)

    meta = config["metadata"]
    fields = config["fields"]
    field_query = ",".join(fields.keys())

    mqtt_host, mqtt_port, mqtt_username, mqtt_password = load_mqtt_settings()
    mqtt_client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2, client_id="xtend-poller")
    if mqtt_username is not None or mqtt_password is not None:
        mqtt_client.username_pw_set(mqtt_username, mqtt_password)
    mqtt_client.connect(mqtt_host, mqtt_port, keepalive=60)
    mqtt_client.loop_start()

    session = requests.Session()
    session.headers.update({"Referer": f"{meta['base_url']}/statistics", "Accept": "*/*"})

    try:
        authenticate(session, meta)
        print("Authenticated and polling every 5s...", flush=True)
    except Exception as e:
        print(f"Auth failed: {e}", file=sys.stderr, flush=True)
        sys.exit(1)

    while True:
        loop_start = time.monotonic()
        try:
            # The Xtend endpoint expects comma separators to remain unescaped.
            stats_url = f"{meta['base_url']}{meta['stats_endpoint']}?fields={field_query}"
            resp = session.get(
                stats_url,
                timeout=4,
            )

            if resp.status_code in (401, 403):
                authenticate(session, meta)
                continue

            resp.raise_for_status()
            raw_stats = resp.json().get("stats", {})
            clean_data = decode_payload(raw_stats, fields, meta["sentinel_unavailable"])

            # Publish JSON to local MQTT broker
            mqtt_client.publish(MQTT_TOPIC, json.dumps(clean_data), qos=0)

        except Exception as e:
            print(f"Poll failed: {e}", file=sys.stderr, flush=True)
            sys.exit(1)  # Systemd restarts cleanly

        # Drift-free sleep so polls happen strictly every 5 seconds
        elapsed = time.monotonic() - loop_start
        time.sleep(max(0.1, POLL_INTERVAL - elapsed))

if __name__ == "__main__":
    main()