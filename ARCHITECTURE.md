# Architecture

An ePaper display HAT sits on top of the Raspbery Pi 2 W and a PoE+USB hub (with pogo pins) is used underneath it.
This makes a nice and compact unit.

The ePaper display will show a few select stats about the heatpump.

The PoE+USB board will power the device and connect it to the LAN.

The Pi will also connect via Wi-Fi to the WLAN hotspot created by Xtend's indoor unit.

```mermaid
flowchart TB
    %% Top Layer: External Networks
    subgraph Networks ["🌐 Network Connections"]
        direction LR
        LAN[("🏠 Home LAN<br/>(PoE Switch)")]
        Heatpump["♨️ Heat Pump<br/>(Xtend Hotspot WLAN)"]
        RemoteMQTT[("Remote MQTT broker<br/>(optional)")]
        NodeRED["Node-RED server<br/>(optional dashboard)"]
    end

    %% Bottom Layer: Hardware Stack
    subgraph PiStack ["Hardware Stack"]
        direction TB
        PoE["🔌 Waveshare PoE/ETH/<br/>USB HUB HAT"]
        Pi["🧠 Raspberry Pi Zero 2 W<br/>(Xtend poller, MQTT publisher & ePaper dashboard)"]
        LocalMQTT[("Local Mosquitto<br/>(default broker)")]
        ePaper["🖥️ Waveshare 2.13inch<br/>Touch e-Paper HAT"]

        PoE -- "5V Power &<br/>USB Ethernet" --> Pi
        Pi -- "SPI / I2C<br/>(GPIO Header)" --> ePaper
        Pi -- "MQTT_REMOTE=false<br/>(default)" --> LocalMQTT
        LocalMQTT -- "Subscribe: xtend/telemetry<br/>(ePaper dashboard)" --> Pi
    end

    %% Connections between Networks and Hardware
    LAN <-- "Ethernet + 802.3af PoE<br/>(Power & SSH)" --> PoE
    Heatpump <-- "Wi-Fi Client<br/>(Local API Queries)" --> Pi
    Pi -. "MQTT_REMOTE=true" .-> RemoteMQTT
    RemoteMQTT -. "Subscribe: xtend/telemetry<br/>(ePaper dashboard)" .-> Pi
    LocalMQTT -- "Subscribe: xtend/telemetry" --> NodeRED
    RemoteMQTT -- "Subscribe: xtend/telemetry" --> NodeRED

    %% Styling (Explicit dark text added for high contrast in Dark & Light themes)
    style Networks fill:none,stroke:none
    style PiStack fill:#f8f9fa,stroke:#333,stroke-width:2px,stroke-dasharray: 5 5,color:#111111
    style Pi fill:#d4edda,stroke:#28a745,stroke-width:2px,color:#0b2e13
    style LocalMQTT fill:#e2e3e5,stroke:#555,stroke-width:1px,color:#111111
    style PoE fill:#cce5ff,stroke:#004085,stroke-width:2px,color:#002752
    style ePaper fill:#fff3cd,stroke:#856404,stroke-width:2px,color:#533f03
```

## Telemetry and MQTT

`xtend_poller.py` authenticates with the Xtend API and polls its configured statistics fields every five seconds. It decodes the returned values using `fields.json`, adds a Unix timestamp, and represents unavailable numeric sensor values as JSON `null`.

The poller publishes each decoded payload as JSON to one configured MQTT broker:

- Default (`MQTT_REMOTE=false`): local Mosquitto at `127.0.0.1:1883`, running on the Pi.
- Optional remote broker (`MQTT_REMOTE=true`): the configured `MQTT_ENDPOINT`, with optional username and password. In this mode, the installer does not install or enable local Mosquitto.
- Topic: `xtend/telemetry`
- QoS: `0`

The poller publishes directly to the selected broker; it does not bridge between local and remote brokers. The ePaper dashboard and other services can subscribe to `xtend/telemetry` independently.

The ePaper dashboard runs as a systemd service at boot, independently of Xtend Wi-Fi availability. It shows interface state and `-` placeholders until telemetry arrives. `EPAPER_REFRESH_INTERVAL` in `settings.env` controls the display update interval.

## Optional Node-RED dashboard

An optional Node-RED server can run on the Pi or another host that can reach the selected MQTT broker. The importable flow is [node-red/xtend-dashboard.json](./node-red/xtend-dashboard.json); it subscribes to `xtend/telemetry` and provides a live dashboard. It requires the FlowFuse Dashboard 2 palette, [`@flowfuse/node-red-dashboard`](https://flows.nodered.org/node/@flowfuse/node-red-dashboard).

Configure the flow's MQTT connection to use the same broker as the poller. With the default local broker, Node-RED running on the Pi can use `127.0.0.1:1883`. For a separate Node-RED host, the broker must be reachable from that host; with a remote broker, configure the flow with the remote endpoint and credentials.
