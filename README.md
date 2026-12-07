# Intergas Xtend monitoring

The [Xtend Split](https://www.intergasheating.co.uk/homeowner/products/xtend-split/) is a great heatpump solution from the company Intergas.
Annoyingly, they limited the web UI built-in the unit to only work on a ephemeral WLAN (that you trigger by pressing a button on the indoor unit). At that point, a purple LED starts blinking slowly and you have a few minutes to connect to a Wi-Fi hostspot with a device. 
When the client disconnects or stops making HTTP requests the WLAN goes down.

## Objectives:

1. Display stats about what the boiler is doing on an e-paper display
1. Relay chosen data points via MQTT to a given target 
1. Create a simple web UI that displays stats about the heatpump (and maybe change some settings), accessible on my home LAN (to prevent from having to connect to the hotspot)

## Bill of materials

- [Pi Zero 2 W](https://www.raspberrypi.com/products/raspberry-pi-zero-2-w/)
- [Waveshare 2.13inch Touch e-Paper HAT](https://www.waveshare.com/wiki/2.13inch_Touch_e-Paper_HAT?srsltid=AY6E963Hf3RcQYHbVGhGW2QRGAlfqep-OSWCdgM45wID_V-eBIHDL2Qt)
- [Waveshare PoE/ETH/USB HUB HAT](https://www.waveshare.com/poe-eth-usb-hub-hat.htm?srsltid=AY6E961UQUa0eJwYTKNlJBAEv-t19gITXsPYno8kuaKbg_RuuIOa-r5K)

## Stack

See [ARCHITECTURE.md](./ARCHITECTURE.md) for the hardware stack and network topology.

## Pi Setup

1. Download [Rasberry Pi Imager](https://www.raspberrypi.com/software/)
1. Run Raspberry Pi Imager
    - Device: Rasbery Pie Zero 2 W
    - OS: Raspberry Pi OS (64-bit)
    - Choose SD card
    - Hostmame (optional): xtendpi (can be used to connect via xtendpi.local)
    - Localisation: Set your timezone + keyboard layout
    - User: 
        - Username: pi
        - Password: set_to_something_secure
        - Confirm password: ... 
    - Wi-Fi: 
        - SSID: Xtend-0000000000 _--> Replace with the SSDI your indoor Xtend unit broadcasts when you press the button_
        - Password: xxx _--> Replace with the password unique to your unit_
        - Confirm password: xxx
    - Remote access:
        - Enable SSH
        - Use public key authenticaiton (upload your public key)
    - Raspberry Pi Connect: leave disable unless you wan to use it.
    - Create the SD card
1. Edit files at the root of the `bootfs` partition that the Raspbery Pi Image created.
    - `config.txt`
        - To enable the PoE Ethernet + USB hub, add `dtoverlay=dwc2,dr_mode=host` at the _bottom_ of the file.
1. Turn on Pi. 
    - Power it via PoE
    - Powering via USB seems a bit finicky, if the ETH + USB hub doesn't seem to initialise, try powering it from the USB+PoE board, or the 1st USB micro socket on the Pi itself. After a few attemps it seems to work.
1. Enable SPI and I2C for the ePaper display:
    - Run `sudo raspi-config`.
    - Go to **Interface Options** and enable **SPI** and **I2C**.
    - Reboot if prompted.
1. Recommended: configure your default SSH key for the SSH client in `~/.ssh/config`.
1. Optional: `ping pixtend.local` and make note of the IP address of your device.
1. SSH into the device: `ssh pi@xtendpi.local` (or `ssh xtendpi` if you set an entry in `~/.ssh/config`)
1. Check you can connect to the Xtend's adhock WiFi network
    - Press the button on the Xtend (the unit's LED should blinking a pink LED at 1 Hz) 
    - Type `nmcli device status` to check the status of devices using the network manager cli.
    - Wait a bit, the WiFi radio should be on and connect automatically?
    - If the Wi-Fi config set in the Rasbertry Pi Imager did not work run this command (it will default to auto-reconnect):
        - `sudo nmcli device wifi connect "Xtend-0000000000" password "xxx" ifname wlan0`
    - The following command should help troubleshoot:
        - Type `sudo nmcli radio wifi on` to ensure wifi is ON, then `sudo nmcli device connect wlan0` to connect.
        - Type `nmcli device status`: you should now see wlan0 as connected to `netplan-wlan0-Xtend-xxxxxxxxxx`
        - `nmcli device show wlan0` to review the IP settings for that connection. You should see a gateway on `10.20.30.1`
        - Once connected, test you can download HTML from the unit with the command below.
    - Run `nmcli -g GENERAL.CON-UUID device show wlan0` and make a note of your unique identifier (see [install.sh](./install.sh)) 👀

Output of a _curl_ command to test that downloading the HTML page from the Xtend web portal works:

```bash
pi@xtendpi:~ $ curl -L -A "Mozilla/5.0 (X11; Linux aarch64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36" "http://10.20.30.1/" --compressed --output ./test.htm
  % Total    % Received % Xferd  Average Speed   Time    Time     Time  Current
                                 Dload  Upload   Total   Spent    Left  Speed
100   916    0   916    0     0  32756      0 --:--:-- --:--:-- --:--:-- 33925
pi@xtendpi:~ $ cat test.htm
<!DOCTYPE html>
<html lang="en">
    <head>
        <meta charset="utf-8" />
        <meta name="description" content="" />
        <meta name="viewport" content="width=device-width, initial-scale=1" />
        
		<link rel="modulepreload" href="/_app/immutable/entry/start.10138344.js">
		<link rel="modulepreload" href="/_app/immutable/chunks/scheduler.f827a23b.js"
		...
```

## Optional Pi Setup

On the pi, the following should be done:

Unless you installed the Rasperry Pi OS Lite, configure the pi to only boot into CLI mode (this should save a lot of RAM):

1. Run sudo raspi-config.
1. Go to System Options > Boot / Auto Login.
1. Reboot.

Install updates: `sudo apt update`

Install vim: `sudo apt install -y vim`

Enabling auto-upgrades:

1. Install unattended-upgrades: `sudo apt install unattended-upgrades`
1. Enable automatic updates: `sudo dpkg-reconfigure --priority=low unattended-upgrades`
1. Review origins configured in `/etc/apt/apt.conf.d/50unattended-upgrades` 

## Reverse engineering the Xtend web UI

When you connect a device to the Xtend hotspot. A web app loads on http://10.20.30.1.

This web app is really nice and lets you see statistics about the heatpump.

From that page you can also "authenticate" with a special "15" code in order to be able to change settings in the service menu.

In order to analyse how the web app works, I used Firefox, enabled the developer tools, turned on "Persist logs" in the net work tab and capture some HTTP traffic. I then saved all those requests to an .HAR file which is a JSON representation of it.
I spotted a file named 'en.7eb29d56.js` that is served for the web app. It contains a reference (in plain english) of all the values that can be retrieved using the xtend API!

An LLM was pointed at those two file and tasked to summarise how it works.

See [Intergas Xtend Heat Pump API & Field Reference](./api-reference.md) and [fields.json](./fields.json).

## Polling the Xtend API

Our script will fetch stats using the `GET /api/stats/values` API call every couple of seconds. This should also keep-alive the Wi-Fi hostpot.

Let's decouple the fetching of the data and what to do with it by installing a local MQTT service on the Pi and pushing the fetched values to it.

Advantages:
- No database calls or complex file operations, or worries about running out of disk space
- Fan-out for free. Multiple scripts or services will be ablet o subscription to our `xtend/telemetry` topic.
- Clean separation of concerns, the script just gets the data, decodes it and publishes a clean JSON payload.

## Deploying to the Pi

Create a local settings file from the tracked example:

```bash
cp settings.example.env settings.env
```

In `settings.env`, replace the example UUID with the Xtend connection UUID for `wlan0`. Find it with:

```bash
ssh xtendpi 'nmcli -g GENERAL.CON-UUID device show wlan0'
```

`settings.env` is ignored by Git; keep the example template unchanged. By default, `MQTT_REMOTE=false` uses a Mosquitto broker installed on the Pi. To use another broker, set `MQTT_REMOTE=true` and configure its endpoint and optional credentials:

```dotenv
MQTT_REMOTE=true
MQTT_ENDPOINT=192.168.10.20:1883
MQTT_USERNAME=xtend-poller
MQTT_PASSWORD=replace-with-your-password
```

`MQTT_ENDPOINT` is a hostname or IP address followed by `:` and the port. Leave the username and password blank if the broker does not require authentication. Do not wrap values in quotes. The installer stores the MQTT settings on the Pi in a file readable only by the poller and ePaper service account and root.

Then, from the project directory, run:

```bash
bash ./install.sh
```

For a first-time installation, you may want to refresh package lists and upgrade existing packages with `bash ./install.sh --upgrade`. 👀

Package-list refreshes are skipped by default to make repeat deployments faster. Add `--update` to refresh APT package lists before installing the project dependencies:

```bash
bash ./install.sh --update
```

To also upgrade the Pi's installed packages, use `--upgrade`:

```bash
bash ./install.sh --upgrade
```

`--upgrade` also runs `apt-get update` first. Both flags apply to full deployments only; `--only` deployments skip APT operations. Without either flag, the installer installs the required packages using the Pi's existing APT package lists. If APT cannot locate a package or its lists are stale, rerun with `--update`.

The script connects using `ssh xtendpi` and installs _Python_ and the required _Python packages_.
It also copies the _poller_, [field map](./fields.json), _ePaper dashboard_, _systemd units_, and _NetworkManager dispatcher_ to their required locations.
With `MQTT_REMOTE=false`, it also installs and enables the local Mosquitto broker and client tools. With `MQTT_REMOTE=true`, it skips installing/enabling the local broker and configures the poller to use the remote endpoint. The Python MQTT client library is installed in either mode because the poller publishes telemetry and the ePaper dashboard subscribes to it. The installer does not enable the poller at boot. Instead, NetworkManager adds the route to `10.20.30.0/24` and starts the poller when the configured Xtend Wi-Fi connection comes up. It stops the poller and removes that route when the connection goes down. The route is installed with `ip route replace`, so rerunning the installer or reconnecting Wi-Fi does not create duplicates.

The ePaper dashboard service is enabled at boot and runs independently of the Xtend Wi-Fi connection. Before the first full deployment, clone Waveshare's Touch e-Paper HAT driver into the SSH user's home directory:

```bash
git clone https://github.com/waveshareteam/Touch_e-Paper_HAT.git ~/Touch_e-Paper_HAT
```

The installer installs the driver's system Python packages. Configure `EPAPER_REFRESH_INTERVAL` in `settings.env` in seconds (default: `30`); for example, use `5` while debugging and a longer interval in normal use. Missing telemetry values appear as `-`. The display shows Ethernet (`eth0`) and Wi-Fi (`wlan0`) interface states, and performs a full refresh every 50 partial updates to limit ghosting.

The installer reads `XTEND_CONNECTION_UUID` from `settings.env`. If you omit that file, it identifies the saved Wi-Fi connection by looking for `Xtend` in its NetworkManager connection name. You can also pass a UUID explicitly:

```bash
bash ./install.sh xtendpi <connection-uuid>
```

After the initial full installation, deploy just one changed file with `--only`:

```bash
bash ./install.sh --only xtend_poller.py
bash ./install.sh --only epaper_dashboard.py
bash ./install.sh --only fields.json
bash ./install.sh --only systemd/wifi-poller.service
bash ./install.sh --only systemd/epaper-display.service
bash ./install.sh --only NetworkManager/99-wifi-poller
```

The file name is relative to the project directory. Single-file deployments skip package installation but still update the MQTT and ePaper settings from `settings.env`; run the full installer first. Deploying the ePaper script also deploys its MQTT helper and systemd unit, then starts the dashboard service. The poller is restarted if the Xtend Wi-Fi connection is active.

The SSH user must have permission to run `sudo`; the script may prompt for its password.

Run `bash ./install.sh` again after changing the poller, field map, ePaper dashboard, or service definitions. The active poller is restarted if the Xtend Wi-Fi connection is currently up; otherwise, the service stays stopped until NetworkManager brings that connection up. The ePaper dashboard is restarted independently of Wi-Fi.

## Monitoring & Debugging

### ePaper display

To check the dashboard service or view its logs, run `systemctl status epaper-display.service` or `journalctl -u epaper-display.service -f`.

### Poller

To view live script output, run `journalctl -u wifi-poller.service -f`
To check if the service is currently active: `systemctl status wifi-poller.service`

### MQTT

To check whether telemetry is being published to MQTT, run this on the Pi:

```bash
mosquitto_sub -h 127.0.0.1 -p 1883 -t 'xtend/telemetry' -v
```

This command applies when `MQTT_REMOTE=false`. With a remote broker, subscribe using your MQTT client's connection details and the configured endpoint. Each received message is printed with its topic and JSON payload. Press `Ctrl+C` to stop listening. If no messages arrive, check that `wifi-poller.service` is active and review its logs with `journalctl -u wifi-poller.service -f`.

## Node-RED dashboard

An importable live dashboard flow is provided in [node-red/xtend-dashboard.json](./node-red/xtend-dashboard.json). It uses the maintained FlowFuse Dashboard 2 package (`@flowfuse/node-red-dashboard`) and subscribes to `xtend/telemetry`.

1. Install Node-RED and the `@flowfuse/node-red-dashboard` package on the device that will host the dashboard.
2. In the Node-RED editor, use **Menu > Import** and select `node-red/xtend-dashboard.json`.
3. We're assuming Node-RED and remote MQTT server run on the same device with the default local broker, deploy the imported flow as-is. Otherwise, edit the flow's MQTT broker configuration to point to the broker used by the poller, including credentials if required.
4. Open `http://<node-red-host>:1880/dashboard/heat-pump`.

<img src="./node-red/node-red-dashboard@2x.png" alt="Xtend heat pump Node-RED dashboard" width="608">

The page groups readings into **Power & efficiency**, **Temperatures**, and **Heating circuit**. Power and efficiency includes a one-hour line chart for heat-pump electrical power, thermal output, and COP; power and COP use separate axes so their different scales remain readable. The temperatures group shows the room setpoint first and outside temperature last. The heating-circuit group shows setpoint, supply, return, derived ΔT, and flow. ΔT is calculated as supply temperature minus return temperature. Chart history is kept in Node-RED memory for one hour and is not persisted across restarts. `N/A` means that field is absent or unavailable in the latest payload.

## ePaper dashboard

[`epaper_dashboard.py`](./epaper_dashboard.py) displays an upright landscape dashboard from the existing `xtend/telemetry` MQTT topic. The last telemetry timestamp is displayed vertically on the right; `eth0` and `wlan0` status and the heat-pump mode appear in the header. The main area shows heat-pump power/COP values, room and outside temperatures, and heating-circuit water setpoint, supply, return, delta, and flow. It displays `-` for unavailable or not-yet-received telemetry. The existing MQTT configuration (including optional remote-broker settings) is reused, and the project installer installs the driver's system Python packages without adding a separate PyPI dependency.

<img src="./epaper-dashboard-preview.png" alt="Sample ePaper dashboard preview at 250 by 122 pixels" width="500">

The preview uses sample telemetry and shows both network interfaces as up.

# Troubleshooting

USB hub not active sometimes after boot. There seems to be race condition preventing from either getting the Pi to have en0 available from the USB hub.

Set Up an Automatic Boot Rebind Service?

1. Create a new systemd service file:bash
sudo nano /etc/systemd/system/usb-rebind.service
Use code with caution.
2. Paste the following configuration:ini
[Unit]
Description=Rebind dwc2 USB controller on boot to detect USB hub
After=multi-user.target

[Service]
Type=oneshot
ExecStartPre=/bin/sleep 5
ExecStart=/bin/sh -c 'echo 3f980000.usb > /sys/bus/platform/drivers/dwc2/unbind && sleep 1 && echo 3f980000.usb > /sys/bus/platform/drivers/dwc2/bind'

[Install]
WantedBy=multi-user.target
Use code with caution.
3. Save and exit (Ctrl+O, Enter, then Ctrl+X).
4. Enable the service:bash
sudo systemctl enable usb-rebind.service
Use code with caution.
5. Test with a full cold boot:
Shut down (sudo shutdown -h now), unplug power for 5 seconds, and power back up with the hub attached.
(Note: If the hub has its own power brick and is physically back-powering the Pi's 5V rail during startup, a software reset won't clear a latched hardware state—in that case, isolating the 5V VBUS pin on the hub's uplink cable will be necessary.)
