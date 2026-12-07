#!/usr/bin/env python3
"""Subscribe to Xtend telemetry and render the ePaper dashboard."""

import json
import logging
import math
import os
import signal
import sys
import threading
from datetime import datetime, timezone
from pathlib import Path

import paho.mqtt.client as mqtt
from PIL import Image, ImageDraw, ImageFont

from mqtt_config import load_mqtt_settings

WAVESHARE_LIB = Path.home() / "Touch_e-Paper_HAT" / "python" / "lib"
sys.path.insert(0, str(WAVESHARE_LIB))

from TP_lib import epd2in13_V4

MQTT_TOPIC = "xtend/telemetry"
EPAPER_REFRESH_INTERVAL = int(os.environ.get("EPAPER_REFRESH_INTERVAL", "30"))
FULL_REFRESH_EVERY = 50
NETWORK_INTERFACE_PATH = Path("/sys/class/net")


def format_value(data: dict[str, object] | None, key: str, decimals: int = 1) -> str:
    value = data.get(key) if data is not None else None
    if (
        isinstance(value, bool)
        or not isinstance(value, (int, float))
        or not math.isfinite(value)
    ):
        return "-"
    return f"{value:.{decimals}f}"


def format_updated_at(data: dict[str, object] | None) -> str:
    value = data.get("timestamp") if data is not None else None
    if (
        isinstance(value, bool)
        or not isinstance(value, (int, float))
        or not math.isfinite(value)
    ):
        return "Updated -"

    try:
        timestamp = datetime.fromtimestamp(value, timezone.utc)
    except (OverflowError, OSError, ValueError):
        logging.warning("Ignoring invalid telemetry timestamp: %r", value)
        return "Updated -"

    return f"Updated {timestamp.isoformat(timespec='seconds').replace('+00:00', 'Z')}"


def interface_state(name: str) -> str:
    try:
        state = (NETWORK_INTERFACE_PATH / name / "operstate").read_text(
            encoding="ascii"
        ).strip()
    except FileNotFoundError:
        return "DOWN"
    except OSError:
        logging.exception("Could not read network interface state for %s", name)
        return "?"
    if state == "up":
        return "UP"
    if state != "unknown":
        return "DOWN"

    try:
        carrier = (NETWORK_INTERFACE_PATH / name / "carrier").read_text(
            encoding="ascii"
        ).strip()
    except FileNotFoundError:
        return "DOWN"
    except OSError:
        logging.exception("Could not read network carrier state for %s", name)
        return "?"
    return "UP" if carrier == "1" else "DOWN"


def render_dashboard(data: dict[str, object] | None, epd) -> Image.Image:
    mode = data.get("hp_working_mode") if data is not None else None
    if isinstance(mode, str):
        mode = mode.removeprefix("HP_WM_").replace("_", " ")
    else:
        mode = "-"

    supply = data.get("ch_water_supply_temp") if data is not None else None
    returned = data.get("ch_water_return_temp") if data is not None else None
    delta = (
        supply - returned
        if isinstance(supply, (int, float))
        and not isinstance(supply, bool)
        and isinstance(returned, (int, float))
        and not isinstance(returned, bool)
        else None
    )
    delta_data = {"delta": delta}

    rows = (
        (
            f"Elec {format_value(data, 'hp_electric_power', 0)}W  "
            f"Heat {format_value(data, 'hp_thermal_power', 0)}W  "
            f"COP {format_value(data, 'cop_instant')}"
        ),
        (
            f"Room {format_value(data, 'room_temp_actual')}C  "
            f"Setpoint {format_value(data, 'room_temp_setpoint')}C"
        ),
        f"Outside {format_value(data, 'outside_temp_filtered')}C",
        (
            f"Water setpoint {format_value(data, 'ch_water_setpoint_temp')}C  "
            f"Supply {format_value(data, 'ch_water_supply_temp')}C"
        ),
        (
            f"Return {format_value(data, 'ch_water_return_temp')}C  "
            f"Delta {format_value(delta_data, 'delta')}C"
        ),
        f"Flow {format_value(data, 'ch_water_flow')} L/min",
    )

    image_width = epd.height
    image_height = epd.width
    image = Image.new("1", (image_width, image_height), 255)
    draw = ImageDraw.Draw(image)
    font = ImageFont.load_default()
    timestamp = format_updated_at(data).removeprefix("Updated ")
    timestamp_image = Image.new(
        "1",
        (int(font.getlength(timestamp)) + 2, 13),
        255,
    )
    ImageDraw.Draw(timestamp_image).text((1, 0), timestamp, font=font, fill=0)
    timestamp_image = timestamp_image.rotate(90, expand=True, fillcolor=255)

    timestamp_panel_width = 18
    timestamp_panel_left = image_width - timestamp_panel_width
    separator_x = timestamp_panel_left - 1
    header_bottom = 22
    draw.line((0, 0, 0, header_bottom), fill=0)
    draw.line((0, header_bottom, separator_x, header_bottom), fill=0)
    draw.line((separator_x, 0, separator_x, image_height - 1), fill=0)

    mode_label = f"Mode: {mode}"
    network_label = (
        f"ETH {interface_state('eth0')} / WLAN {interface_state('wlan0')}"
    )
    draw.text((4, 7), mode_label, font=font, fill=0)
    network_x = separator_x - 4 - font.getlength(network_label)
    draw.text((network_x, 7), network_label, font=font, fill=0)

    line_height = 15
    first_row_y = header_bottom + 7
    for row_index, row in enumerate(rows):
        draw.text(
            (4, first_row_y + row_index * line_height),
            row,
            font=font,
            fill=0,
        )

    timestamp_x = timestamp_panel_left + (
        timestamp_panel_width - timestamp_image.width
    ) // 2
    timestamp_y = (image_height - timestamp_image.height) // 2
    image.paste(timestamp_image, (timestamp_x, timestamp_y))
    return image


def main() -> None:
    if EPAPER_REFRESH_INTERVAL < 1:
        raise ValueError("EPAPER_REFRESH_INTERVAL must be a positive number of seconds")

    mqtt_host, mqtt_port, mqtt_username, mqtt_password = load_mqtt_settings()
    telemetry_lock = threading.Lock()
    latest_telemetry: dict[str, object] | None = None

    def on_connect(client, userdata, flags, reason_code, properties) -> None:
        if reason_code.is_failure:
            logging.warning("MQTT connection failed: %s", reason_code)
            return
        result, _ = client.subscribe(MQTT_TOPIC, qos=0)
        if result != mqtt.MQTT_ERR_SUCCESS:
            logging.error("Could not subscribe to MQTT topic %s", MQTT_TOPIC)
        else:
            logging.info("Subscribed to MQTT topic %s", MQTT_TOPIC)

    def on_message(client, userdata, message) -> None:
        nonlocal latest_telemetry
        try:
            payload = json.loads(message.payload)
        except (UnicodeDecodeError, json.JSONDecodeError):
            logging.warning("Ignoring invalid JSON on MQTT topic %s", message.topic)
            return
        if not isinstance(payload, dict):
            logging.warning("Ignoring non-object MQTT payload on topic %s", message.topic)
            return
        with telemetry_lock:
            latest_telemetry = payload

    mqtt_client = mqtt.Client(
        mqtt.CallbackAPIVersion.VERSION2,
        client_id="xtend-epaper",
    )
    if mqtt_username is not None or mqtt_password is not None:
        mqtt_client.username_pw_set(mqtt_username, mqtt_password)
    mqtt_client.on_connect = on_connect
    mqtt_client.on_message = on_message
    mqtt_client.reconnect_delay_set(min_delay=1, max_delay=30)

    epd = epd2in13_V4.EPD()
    display_initialized = False
    mqtt_loop_started = False
    shutdown = threading.Event()

    def request_shutdown(_signum: int, _frame: object) -> None:
        shutdown.set()

    signal.signal(signal.SIGTERM, request_shutdown)
    signal.signal(signal.SIGINT, request_shutdown)

    try:
        if epd.init(epd.FULL_UPDATE) != 0:
            raise RuntimeError("Could not initialize the e-paper display")
        display_initialized = True

        initial_image = render_dashboard(None, epd)
        epd.displayPartBaseImage(epd.getbuffer(initial_image))
        if epd.init(epd.PART_UPDATE) != 0:
            raise RuntimeError("Could not initialize partial e-paper updates")

        mqtt_client.connect_async(mqtt_host, mqtt_port, keepalive=60)
        mqtt_client.loop_start()
        mqtt_loop_started = True
        logging.info(
            "ePaper dashboard running; refreshing every %s seconds",
            EPAPER_REFRESH_INTERVAL,
        )

        partial_refresh_count = 0
        while not shutdown.wait(EPAPER_REFRESH_INTERVAL):
            with telemetry_lock:
                data = latest_telemetry.copy() if latest_telemetry is not None else None
            image = render_dashboard(data, epd)

            if partial_refresh_count >= FULL_REFRESH_EVERY:
                if epd.init(epd.FULL_UPDATE) != 0:
                    raise RuntimeError("Could not initialize a full e-paper refresh")
                epd.displayPartBaseImage(epd.getbuffer(image))
                if epd.init(epd.PART_UPDATE) != 0:
                    raise RuntimeError("Could not initialize partial e-paper updates")
                partial_refresh_count = 0
            else:
                epd.displayPartial_Wait(epd.getbuffer(image))
                partial_refresh_count += 1
    finally:
        try:
            if mqtt_loop_started:
                try:
                    mqtt_client.disconnect()
                finally:
                    mqtt_client.loop_stop()
        finally:
            try:
                if display_initialized:
                    epd.sleep()
            finally:
                epd.Dev_exit()


if __name__ == "__main__":
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
    )
    main()
