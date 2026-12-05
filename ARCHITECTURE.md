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
    end

    %% Bottom Layer: Hardware Stack
    subgraph PiStack ["Hardware Stack"]
        direction TB
        PoE["🔌 Waveshare PoE/ETH/<br/>USB HUB HAT"]
        Pi["🧠 Raspberry Pi Zero 2 W<br/>(Monitor & API Client)"]
        ePaper["🖥️ Waveshare 2.13inch<br/>Touch e-Paper HAT"]

        PoE -- "5V Power &<br/>USB Ethernet" --> Pi
        Pi -- "SPI / I2C<br/>(GPIO Header)" --> ePaper
    end

    %% Connections between Networks and Hardware
    LAN <-- "Ethernet + 802.3af PoE<br/>(Power & SSH)" --> PoE
    Heatpump <-- "Wi-Fi Client<br/>(Local API Queries)" --> Pi

    %% Styling (Explicit dark text added for high contrast in Dark & Light themes)
    style Networks fill:none,stroke:none
    style PiStack fill:#f8f9fa,stroke:#333,stroke-width:2px,stroke-dasharray: 5 5,color:#111111
    style Pi fill:#d4edda,stroke:#28a745,stroke-width:2px,color:#0b2e13
    style PoE fill:#cce5ff,stroke:#004085,stroke-width:2px,color:#002752
    style ePaper fill:#fff3cd,stroke:#856404,stroke-width:2px,color:#533f03
```

## Telemetry and MQTT

`xtend_poller.py` authenticates with the Xtend API and polls its configured statistics fields every five seconds. It decodes the returned values using `fields.json`, adds a Unix timestamp, and represents unavailable numeric sensor values as JSON `null`.

The poller publishes each decoded payload as JSON to the local Mosquitto MQTT broker running on the Pi:

- Broker: `127.0.0.1:1883`
- Topic: `xtend/telemetry`
- QoS: `0`

Other local services can subscribe to `xtend/telemetry` to consume the telemetry independently of the poller.
