# Intergas Xtend Heat Pump API & Field Reference

## API Connection & Keep-Alive Protocol
* **Base URL:** `http://10.20.30.1`
* **Keep-Alive Interval:** Poll every **2 seconds** to prevent the heat pump's Wi-Fi access point from timing out and shutting off.
* **Authentication Handshake:**
  * **Endpoint:** `POST /api/auth`
  * **Body:** `{"code": "15"}` (Service role; sets `Cookie: auth=...` automatically in a session)
* **Telemetry Polling:**
  * **Summary Endpoint (32 fields):** `GET /api/stats/values?fields=7940,79b3,7921,7e2c,77c3,7e51,77d2,f9f2,7ed3,629c,6280,621d,62ed,503e,5088,5077,5041,50f2,62d1,620f,6206,8439,47e0,7e7a,7774,77de,6115,61ba,61eb,610b,6101,6117`
  * **Full Statistics Endpoint (83 fields):** `GET /api/stats/values?fields=79b3,7921,7940,50f2,503e,5041,5088,5077,50ae,50f7,5099,506a,63f0,63b3,63df,6a8e,6ac5,6a6c,71a7,7160,6a53,6a8d,8e00,8ef9,8e37,8e18,f9f2,65b0,6579,7ed3,629c,6280,62e7,7767,65d9,6505,77c3,7e51,77d2,65c1,6cfb,6c33,65a7,658a,6c8a,6c61,6578,65d0,6c66,62d1,b28c,b2bc,84d1,7e2c,8439,4133,6c53,6c26,6ceb,7ee6,7e81,7e31,4e3a,4eeb,4e13,4a22,4a3c,4aeb,5008,63a7,5051,63e4,6a28,6a78,503f,2963,4a76,50ff,6358,5031,6339,5098,7fec`
* **Sentinel / Unavailable Value:** `32767` (`0x7FFF`) indicates an unconnected sensor or unavailable metric (rendered as `-` in the web UI).

---

## 1. Temperatures

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `79b3` | Room / Inside — Actual Temperature | `0.01` | `°C` | Thermostat actual temperature |
| `7921` | Room / Inside — Setpoint | `0.01` | `°C` | Thermostat target temperature |
| `7e7a` | Outside Temperature (Raw / Uncalibrated) | `1` | `°C` | Used on summary view |
| `62d1` | Outside Temperature (System / Filtered) | `0.01` | `°C` | Used on statistics view |
| `7767` | Ambient / Reference Temperature | `0.01` | `°C` | Control loop temperature reference |
| `6280` | CH Water — Return | `0.01` | `°C` | System return temperature |
| `621d` | CH Water — Supply | `0.01` | `°C` | System supply temperature (summary) |
| `62e7` | CH Water — Supply (Live Stats) | `0.01` | `°C` | System supply temperature (statistics) |
| `62ed` | CH Water — Setpoint | `0.01` | `°C` | Target CH water temperature |
| `620f` | CH Water — Aux Supply 1 | `0.01` | `°C` | `32767` = not connected |
| `6206` | CH Water — Aux Return 1 | `0.01` | `°C` | `32767` = not connected |
| `7ee6` | Boiler — Return Temperature | `0.01` | `°C` | `32767` = not connected via OpenTherm |
| `7e81` | Boiler — Supply Temperature | `0.01` | `°C` | `32767` = not connected via OpenTherm |
| `7e31` | Boiler — Setpoint | `0.01` | `°C` | `32767` = not connected via OpenTherm |

---

## 2. Hydraulics & Flow

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `7ed3` | CH Water — Pressure | `0.01` | `bar` | `32767` = OpenTherm pressure disabled |
| `629c` | CH Water — Flow | `0.01` | `l/min` | System water flow rate |

---

## 3. Refrigeration Cycle & Heat Pump Actuators

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `65b0` | Discharge Gas Pressure | `0.01` | `bar` | High-side refrigerant pressure |
| `6579` | Suction Pressure | `0.01` | `bar` | Low-side refrigerant pressure |
| `65d9` | Exhaust Gas Temperature | `0.01` | `°C` | Compressor discharge temperature |
| `6505` | Suction Line Gas Temperature | `0.01` | `°C` | Compressor suction temperature |
| `65c1` | Evaporator Temperature | `0.01` | `°C` | Outdoor coil temperature |
| `6cfb` | Condensor Gas Temperature | `0.01` | `°C` | Refrigerant gas side |
| `6c33` | Condensor Liquid Temperature | `0.01` | `°C` | Refrigerant liquid side |
| `6c53` | Suction Line Overheat (Superheat) | `0.01` | `°C` | Suction superheat |
| `6c26` | Discharge Overheat (Superheat) | `0.01` | `°C` | Discharge superheat |
| `6ceb` | Subcooling | `0.01` | `°C` | Condenser subcooling |
| `65a7` | Compressor Frequency (Actual) | `0.01` | `Hz` | Current compressor frequency |
| `658a` | Compressor Frequency (Target) | `0.01` | `Hz` | Requested compressor frequency |
| `6c8a` | Fan Speed (Actual) | `1` | `rpm` | Outdoor unit fan RPM |
| `6c61` | Fan Speed (Target) | `1` | `rpm` | Outdoor unit fan target RPM |
| `6c66` | Electronic Expansion Valve (EEV) Position | `1` | `steps` | EEV opening steps |
| `6578` | Heat Pump Working Mode | `1` | Enum | `0`: Cooling, `1`: Heating, `2`: Defrosting, `3`: Pumpdown, `255`: Undefined |
| `65d0` | Heat Pump Relay / Actuator Bitmask | `1` | Bitmask | Bit `0`: Compressor, `1`: Waterpump, `2`: 4-Way Valve (`0`=Heating, `1`=Cooling), `3`: Fan, `4`: Antifreeze Strip, `5`: Crank Heater, `6`: Spray Valve, `7`: Aux Heater, `8`: DHW Pump, `9`: 3-Way Valve |

---

## 4. Instantaneous Power & Efficiency

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `50f2` | Heat Pump — Electric Power Retrieved | `1` | `W` | Instantaneous electrical draw |
| `503e` | Heat Pump — Thermal Output | `1` | `W` | Instantaneous heat pump thermal power |
| `5088` | Boiler — Thermal Output | `1` | `W` | Instantaneous gas boiler thermal power |
| `5077` | Total Thermal Output | `1` | `W` | Combined heat pump + boiler thermal power |
| `5041` | Instantaneous COP | `0.1` | `COP` | Current Coefficient of Performance |
| `84d1` | Boiler — Modulation Level | `0.01` | `%` | `32767` = not available |

---

## 5. Energy & COP Counters (Previous Day vs. Total)

### Central Heating (CH)

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `50ae` | Heat Pump Electric Used — Previous Day | `0.1` | `kWh` | CH electricity consumed yesterday |
| `50f7` | Heat Pump Electric Used — Total | `0.1` | `kWh` | CH lifetime electricity consumed |
| `5099` | Heat Pump Thermal Generated — Previous Day | `0.1` | `kWh` | CH heat generated yesterday |
| `506a` | Heat Pump Thermal Generated — Total | `0.1` | `kWh` | CH lifetime heat generated |
| `5008` | Boiler Thermal Generated — Previous Day | `0.1` | `kWh` | Boiler CH heat yesterday |
| `5051` | Boiler Thermal Generated — Total | `0.1` | `kWh` | Boiler CH lifetime heat |
| `503f` | Heat Pump CH COP — Previous Day | `0.1` | `COP` | Average CH COP yesterday (Total COP is calculated as `506a / 50f7`) |

### Domestic Hot Water (DHW)

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `50ff` | Heat Pump Electric Used (DHW) — Previous Day | `0.1` | `kWh` | DHW electricity yesterday |
| `5031` | Heat Pump Electric Used (DHW) — Total | `0.1` | `kWh` | DHW lifetime electricity |
| `5098` | Heat Pump Thermal Generated (DHW) — Previous Day | `0.1` | `kWh` | DHW heat yesterday |
| `2963` | Heat Pump Thermal Generated (DHW) — Total | `0.1` | `kWh` | DHW lifetime heat |
| `4a76` | Boiler Thermal Generated (DHW) — Previous Day | `1` | `kWh` | Boiler DHW heat yesterday |
| `4aeb` | Boiler Thermal Generated (DHW) — Total | `1` | `kWh` | Boiler DHW lifetime heat |
| `7fec` | Heat Pump DHW COP — Previous Day | `1` | `COP` | Average DHW COP yesterday |

### Cooling

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `b28c` | Heat Pump Electric Used (Cooling) — Previous Day | `1` | `kWh` | Cooling electricity yesterday |
| `b2bc` | Heat Pump Electric Used (Cooling) — Total | `1` | `kWh` | Cooling lifetime electricity |
| `8439` | Heat Pump Thermal Generated (Cooling) — Previous Day | `1` | `kWh` | Cooling energy yesterday (negated in UI) |
| `4133` | Heat Pump Thermal Generated (Cooling) — Total | `1` | `kWh` | Cooling lifetime energy (negated in UI) |

---

## 6. Runtime & Cycle Counters

### Heat Pump Runtimes & Starts

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `63f0` | Compressor Starts — CH | `1` | `#` | Total CH compressor starts |
| `63a7` | Compressor Starts — DHW | `1` | `#` | Total DHW compressor starts |
| `63e4` | Compressor Starts — Cooling | `1` | `#` | Total cooling compressor starts |
| `63b3` | Compressor Runtime — CH | `1` | `hours` | Total CH compressor hours |
| `6358` | Compressor Runtime — DHW | `1` | `hours` | Total DHW compressor hours |
| `6339` | Compressor Runtime — Cooling | `1` | `hours` | Total cooling compressor hours |
| `63df` | Hours on Power (Uptime) | `1` | `hours` | Total powered-on hours |
| `6a8e` | Power Cycles | `1` | `#` | Total power-on cycles |
| `6ac5` | Defrost Cycles | `1` | `#` | Total defrost cycles |
| `4e3a` | DHW Pump Hours | `1` | `hours` | Domestic hot water pump runtime |
| `4eeb` | Crank Heater Hours | `1` | `hours` | Compressor crankcase heater runtime |
| `4e13` | Base Pan Heater Hours | `1` | `hours` | Outdoor unit base pan heater runtime |
| `4a22` | DHW Pump Starts | `1` | `#` | Domestic hot water pump start count |
| `4a3c` | Crank Heater Starts | `1` | `#` | Crankcase heater start count |
| `4aeb` | Base Pan Heater Starts | `1` | `#` | Base pan heater start count |

### Gas Boiler Runtimes & Starts

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `71a7` | Boiler Starts | `1` | `#` | Total gas boiler ignitions |
| `7160` | Boiler Flame Loss | `1` | `#` | Flame loss events |
| `6a53` | Boiler Runtime — CH | `1` | `hours` | Boiler CH operating hours |
| `6a8d` | Boiler Runtime — DHW | `1` | `hours` | Boiler DHW operating hours |
| `6a6c` | Boiler Runtime — Auxiliary | `1` | `hours` | Secondary boiler runtime counter |
| `6a28` | Boiler Counter (Aux 1) | `1` | `#` | Secondary boiler statistic |
| `6a78` | Boiler Counter (Aux 2) | `1` | `#` | Secondary boiler statistic |

---

## 7. Status, Operating Modes & Bitmasks

| Hex Key | UI Label | Factor | Unit | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `7e51` | Operating Mode / Device Status | `1` | Enum | `0`: OpenTherm, `15`: Boiler Ext, `24`: Frost, `37`: CH RF, `85`: Sensor Test, `86`: Commissioning, `87`: Crank Heating, `88`: Commissioning Waiting, `102`: Central Heating (`CH`), `103`: CH Wait, `104`: Defrosting, `105`: Defrost Wait, `106`: Defrost Wait Flow, `107`: CH Blocked by SGReady, `117`: Starting Cooling, `118`: Cooling, `119`: Cooling Wait, `120`: Cooling Blocked SGReady, `121`: Cooling Wait Flow, `122`: Cooling Condense Protection, `126`: Standby, `127`: Switched Off, `153`: Postrun Boiler, `170`: Service, `171`: Selftest, `189`: Postrun Cooling, `204`: DHW, `205`: DHW HReco, `206`: DHW Legionella, `207`: DHW Wait, `230`: Starting CH, `231`: Postrun CH, `240`: Boiler Int, `255`: Heatup |
| `7e2c` | System Commissioning State | `1` | Enum | `88`: Waiting for commissioning button press, `255`: Normal |
| `77c3` | Control Flags (Silent Mode) | `1` | Bitmask | Bit `0`: LowLoadEnable, `1`: ControlSupplyTemp, `2`: ProgressiveTempReq, `3`: **SilentModeActive**, `4`: ForceMaxPower, `5`: RegulateMaxPower, `6`: WasAtMinFreq, `7`: CompressorWasOn |
| `77d2` | System Hardware Status | `1` | Bitmask | Bit `0`: dhwPumpOn, `1`: chPumpOn, `2`: pressureDetected, `3`: systemFlowDetected, `4`: dhwFlowDetected, `5`: compressorRunning, `6`: switched_on, `7`: boiler_ot_connected, `8`: boiler_requested, `9`: ot1_connected, `10`: ot1_shortcircuit, `11`: ot2_connected, `12`: ot2_shortcircuit, `13`: commissioning, `14`: gateway_connected |
| `f9f2` | Heat Demand & Bivalent Flags | `1` | Bitmask | Bit `0`: HeatpumpNotAllowed, `1`: HPFailedBackupActive, `2`: BoilerNeeded, `3`: HPCopEfficiencyOkay, `4`: InitialDelayDone, `5`: StartWithBoilerImmediately, `6`: BackupReqPrev, `7`: **HeatpumpRequested**, `8`: **BoilerRequested**, `9`: **BoilerActualState** (Flame), `10`: BoilerOpenLoopControl, `11`: BoilerFlameDetected, `12`: BoilerFlameDurShort, `13`: LowLoadDetected, `14`: DefrostActive, `15`: BlockHpClockProgram |
| `7fec` | Heat Pump Block Reason | `1` | Enum | `0`: None, `1`: No Demand, `2`: Lockout, `3`: Heatpump Fault, `4`: Cold Start Override, `5`: Overtemperature, `6`: Passive Defrost, `7`: Active Defrost Prohibited, `8`: Sensor Cal, `32`: Outside ODU Range, `33`: High Watertemp, `34`: Low Outdoortemp, `35`: SGReady, `36`: Boiler Only Op, `37`: Clock Program, `38`: COP Low, `39`: No TOD Sensor, `40`: Low Watertemp, `41`: High Outdoortemp, `42`: DHW Backup Active, `43`: DM Control Stop, `44`: External Power Limit, `255`: Unknown |
| `47e0` | Firmware Version | String | — | e.g. `"V0.91-"` |

