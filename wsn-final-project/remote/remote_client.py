#!/usr/bin/env python3
import paho.mqtt.client as mqtt
import json, time

MQTT_BROKER = 'broker.hivemq.com'
MQTT_PORT   = 1883
MQTT_CMD    = 'wsn/cmd'
MQTT_REPLY  = 'wsn/reply'
MQTT_SENSOR = 'wsn/sensor/#'

def on_connect(client, userdata, flags, rc, props=None):
    if rc == 0:
        print('[MQTT] Connected to broker')
        client.subscribe(MQTT_REPLY)
        client.subscribe(MQTT_SENSOR)
    else:
        print(f'[MQTT] Connection failed rc={rc}')

def on_message(client, userdata, message):
    topic = message.topic
    try:
        data = json.loads(message.payload.decode())
        if 'wsn/sensor' in topic:
            nodeId = data.get('nodeId', '?')
            temp   = data.get('temperature', 0)
            batt   = data.get('battery', 0)
            ts     = data.get('ts', '')
            print(f'\r[SENSOR] time {ts}, node {nodeId}, '
                  f'temp {temp:.1f}C, batt {batt:.2f}V')
        elif topic == MQTT_REPLY:
            cmd     = data.get('cmd', '?')
            results = data.get('results', [])
            print(f'\r[REPLY] command: {cmd}')
            for r in results:
                nodeId = r.get('nodeId', '?')
                if 'temperature' in r:
                    print(f'  node {nodeId}, temperature {r["temperature"]}C')
                elif 'voltage' in r:
                    print(f'  node {nodeId}, voltage {r["voltage"]}V')
                elif 'led' in r:
                    print(f'  node {nodeId}, led {r["led"]}')
                elif 'channel' in r:
                    print(f'  node {nodeId}, channel {r["channel"]}')
                elif 'tx-power' in r:
                    print(f'  node {nodeId}, tx-power {r["tx-power"]}')
                elif 'uptime' in r:
                    print(f'  node {nodeId}, uptime {r["uptime"]}')
                elif 'globaltime' in r:
                    print(f'  node {nodeId}, globaltime {r["globaltime"]}')
                elif 'prr' in r:
                    print(f'  node {nodeId}, prr {r["prr"]}%')
                elif 'route' in r:
                    print(f'  node {nodeId}, route {r["route"]}')
                elif 'stats' in r:
                    print(f'  node {nodeId}, stats {r["stats"]}')
                else:
                    print(f'  {r}')
        print('remote$ ', end='', flush=True)
    except Exception as e:
        print(f'[MSG error] {e}')

def main():
    print('=' * 50)
    print('  WSN Remote Client — Internet Control')
    print('=' * 50)

    client = mqtt.Client(mqtt.CallbackAPIVersion.VERSION2)
    client.on_connect = on_connect
    client.on_message = on_message
    client.connect(MQTT_BROKER, MQTT_PORT, keepalive=60)
    client.loop_start()
    time.sleep(2)

    print('Commands:')
    print('  get-temp      get-voltage   get-led       set-led <0-7>')
    print('  get-channel   get-tx-power  get-uptime    get-globaltime')
    print('  get-prr       get-stats     get-route')
    print("Type 'quit' to exit\n")

    while True:
        try:
            print('remote$ ', end='', flush=True)
            line = input().strip()
            if not line:
                continue
            if line.lower() in ('quit', 'exit', 'q'):
                print('Bye.')
                break
            parts = line.split()
            cmd   = parts[0]
            arg   = int(parts[1]) if len(parts) > 1 else 0
            payload = json.dumps({'cmd': cmd, 'arg': arg})
            client.publish(MQTT_CMD, payload)
            print(f'[Sent] {cmd} arg={arg}')
        except KeyboardInterrupt:
            print('\nBye.')
            break
    client.loop_stop()

if __name__ == '__main__':
    main()
