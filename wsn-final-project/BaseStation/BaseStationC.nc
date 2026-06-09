#include "SensorMsg.h"

module BaseStationC {
    uses interface Boot;
    uses interface SplitControl as AMControl;
    uses interface Receive;
    uses interface Leds;
    uses interface AMSend as SerialSend;
    uses interface SplitControl as SerialControl;
    uses interface Packet;
}
implementation {
    message_t serialPkt;
    bool serialBusy = FALSE;

    event void Boot.booted() {
        call SerialControl.start();
    }

    event void SerialControl.startDone(error_t err) {
        if (err == SUCCESS) {
            call AMControl.start();
        } else {
            call SerialControl.start();
        }
    }

    event void SerialControl.stopDone(error_t err) {}

    event void AMControl.startDone(error_t err) {
        if (err != SUCCESS) {
            call AMControl.start();
        } else {
            call Leds.led0On();
        }
    }

    event void AMControl.stopDone(error_t err) {}

    event message_t* Receive.receive(message_t* msg, void* payload, uint8_t len) {
        if (len == sizeof(SensorMsg) && !serialBusy) {
            SensorMsg* in = (SensorMsg*) payload;
            SensorMsg* out = (SensorMsg*)(call Packet.getPayload(&serialPkt, sizeof(SensorMsg)));
            if (out == NULL) return msg;
            out->nodeId = in->nodeId;
            out->seqNum = in->seqNum;
            out->temperature = in->temperature;
            out->battery = in->battery;
            if (call SerialSend.send(AM_BROADCAST_ADDR, &serialPkt, sizeof(SensorMsg)) == SUCCESS) {
                serialBusy = TRUE;
                call Leds.led1Toggle();
            }
        }
        return msg;
    }

    event void SerialSend.sendDone(message_t* msg, error_t err) {
        serialBusy = FALSE;
    }
}
