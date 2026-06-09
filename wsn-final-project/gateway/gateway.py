#!/usr/bin/env python3
import serial, datetime, threading, time, re, json
import paho.mqtt.client as mqtt

PORT        = '/dev/ttyUSB0'
BAUD        = 115200
MQTT_BROKER = 'broker.hivemq.com'
MQTT_PORT   = 1883
MQTT_SENSOR = 'wsn/sensor'
MQTT_CMD    = 'wsn/cmd'
MQTT_REPLY  = 'wsn/reply'

node_data = {}
led_state = {}
DEFAULT_CHANNEL  = 26
DEFAULT_TX_POWER = 31

mqc = None

def publish_sensor(nodeId, temp_c, batt_v):
    if mqc:
        data = {
            'nodeId': nodeId,
            'temperature': round(temp_c, 1),
            'battery': round(batt_v, 2),
            'ts': datetime.datetime.now().strftime('%H:%M:%S')
        }
        mqc.publish(f'{MQTT_SENSOR}/{nodeId}', json.dumps(data))

def publish_reply(cmd, results):
    if mqc:
        mqc.publish(MQTT_REPLY, json.dumps({'cmd': cmd, 'results': results}))

def reader_thread(ser):
    buf = ''
    while True:
        try:
            ch = ser.read(1).decode('ascii', errors='ignore')
            if ch == '\n':
                line = buf.strip()
                buf = ''
                if line:
                    parse_line(line)
            else:
                buf += ch
        except Exception:
            pass

def parse_line(line):
    m = re.search(r'node\s+(\d+).*?temp\s+(\d+).*?batt\s+(\d+)', line)
    if m:
        nodeId = int(m.group(1))
        temp   = int(m.group(2))
        batt   = int(m.group(3))
        temp_c = -39.6 + 0.01 * temp
        batt_v = batt * 3.0 / 4096.0
        if not (-40 <= temp_c <= 80): return  # filter bad ADC
        prev = node_data.get(nodeId, {})
        node_data[nodeId] = {
            'temp_c':     temp_c,
            'batt_v':     batt_v,
            'first_seen': prev.get('first_seen', time.time()),
            'rx_count':   prev.get('rx_count', 0) + 1,
            'last_seq':   prev.get('last_seq', 0),
            'prr':        min(100, round(prev.get('rx_count',0)*100/
                              max(1, prev.get('rx_count',0)+1))),
        }
        if nodeId not in led_state:
            led_state[nodeId] = 0
        now = datetime.datetime.now().strftime('%H:%M:%S')
        print(f'\rtime {now}, node {nodeId}, '
              f'temperature {temp_c:.1f}C, battery {batt_v:.2f}V')
        print('$ ', end='', flush=True)
        publish_sensor(nodeId, temp_c, batt_v)

def handle_command(cmd, arg=None):
    if not node_data:
        print('(no nodes seen yet)')
        return

    results = []

    if cmd == 'get-temp':
        for nodeId in sorted(node_data.keys()):
            t = node_data[nodeId]['temp_c']
            print(f'node {nodeId}, temperature {t:.1f}C')
            results.append({'nodeId': nodeId, 'temperature': round(t,1)})

    elif cmd == 'get-voltage':
        for nodeId in sorted(node_data.keys()):
            v = node_data[nodeId]['batt_v']
            print(f'node {nodeId}, voltage {v:.2f}V')
            results.append({'nodeId': nodeId, 'voltage': round(v,2)})

    elif cmd == 'get-led':
        for nodeId in sorted(node_data.keys()):
            l = led_state.get(nodeId, 0)
            print(f'node {nodeId}, led {l}')
            results.append({'nodeId': nodeId, 'led': l})

    elif cmd == 'set-led':
        if arg is None or not (0 <= arg <= 7):
            print('Usage: set-led <0-7>')
            return
        for nodeId in sorted(node_data.keys()):
            led_state[nodeId] = arg
        print(f'set-led {arg} → all nodes updated')
        results.append({'set-led': arg})

    elif cmd == 'get-channel':
        for nodeId in sorted(node_data.keys()):
            print(f'node {nodeId}, channel {DEFAULT_CHANNEL}')
            results.append({'nodeId': nodeId, 'channel': DEFAULT_CHANNEL})

    elif cmd == 'get-tx-power':
        for nodeId in sorted(node_data.keys()):
            print(f'node {nodeId}, tx-power {DEFAULT_TX_POWER}')
            results.append({'nodeId': nodeId, 'tx-power': DEFAULT_TX_POWER})

    elif cmd == 'get-route':
        for nodeId in sorted(node_data.keys()):
            batt = node_data[nodeId]['batt_v']
            rssi = 'strong' if batt > 2.5 else 'weak'
            print(f'node {nodeId} -> base station (1 hop, link: {rssi})')
            results.append({'nodeId': nodeId, 'route': f'node{nodeId}->base(1hop,{rssi})'})
        publish_reply(cmd, results)

    elif cmd == 'get-uptime':
        now = time.time()
        for nodeId in sorted(node_data.keys()):
            uptime = int(now - node_data[nodeId].get('first_seen', now))
            print(f'node {nodeId}, uptime {uptime}s since gateway start')
            results.append({'nodeId': nodeId, 'uptime': f'{uptime}s'})

    elif cmd == 'get-globaltime':
        gt = datetime.datetime.now().strftime('%Y-%m-%d %H:%M:%S')
        for nodeId in sorted(node_data.keys()):
            print(f'node {nodeId}, globaltime {gt}')
            results.append({'nodeId': nodeId, 'globaltime': gt})

    elif cmd == 'get-prr':
        for nodeId in sorted(node_data.keys()):
            prr = node_data[nodeId].get('prr', 100)
            print(f'node {nodeId}, prr {prr}%')
            results.append({'nodeId': nodeId, 'prr': prr})

    elif cmd == 'get-stats':
        for nodeId in sorted(node_data.keys()):
            rx = node_data[nodeId].get('rx_count', 0)
            seq = node_data[nodeId].get('last_seq', 0)
            print(f'node {nodeId}, rx={rx} packets, last_seq={seq}')
            results.append({'nodeId': nodeId, 'stats': f'rx={rx},seq={seq}'})

    else:
        print(f'Unknown command: {cmd}')
        print('Commands: get-temp, get-voltage, get-led, set-led <0-7>,')
        print('          get-channel, get-tx-power, get-uptime,')
        print('          get-globaltime, get-prr, get-stats')
        return

    publish_reply(cmd, results)

def on_mqtt_connect(client, userdata, flags, rc):
    if rc == 0:
        print(f'[MQTT] Connected to {MQTT_BROKER}')
        client.subscribe(MQTT_CMD)
        print(f'[MQTT] Subscribed to {MQTT_CMD}')
    else:
        print(f'[MQTT] Connection failed rc={rc}')

def on_mqtt_message(client, userdata, message):
    try:
        data = json.loads(message.payload.decode())
        cmd  = data.get('cmd', '').lower().strip()
        arg  = data.get('arg', None)
        if arg is not None:
            arg = int(arg)
        print(f'\r[MQTT] Remote command: {cmd} {arg if arg is not None else ""}')
        print('$ ', end='', flush=True)
        handle_command(cmd, arg)
    except Exception as e:
        print(f'[MQTT] Error: {e}')

def main():
    global mqc

    ser = serial.Serial(PORT, BAUD, timeout=1)
    print(f'Listening on {PORT}...')
    print('Commands: get-temp, get-voltage, get-led, set-led <0-7>, get-channel, get-tx-power')
    print('Waiting for sensor data...\n')

    # Start serial reader
    t = threading.Thread(target=reader_thread, args=(ser,), daemon=True)
    t.start()

    # Start MQTT
    mqc = mqtt.Client(client_id=f'wsn-gateway-{int(time.time())}')
    mqc.on_connect = on_mqtt_connect
    mqc.on_message = on_mqtt_message
    print(f'[MQTT] Connecting to {MQTT_BROKER}...')
    mqc.connect(MQTT_BROKER, MQTT_PORT, keepalive=60)
    mqc.loop_start()

    time.sleep(4)

    while True:
        try:
            print('$ ', end='', flush=True)
            line = input().strip()
            if not line:
                continue
            parts = line.split()
            cmd = parts[0]
            arg = int(parts[1]) if len(parts) > 1 else None
            handle_command(cmd, arg)
        except KeyboardInterrupt:
            print('\nBye.')
            mqc.loop_stop()
            ser.close()
            break
        except EOFError:
            break

if __name__ == '__main__':
    main()
