#include "SensorMsg.h"

configuration BaseStationAppC {}
implementation {
    components BaseStationC;
    components MainC;
    components ActiveMessageC;
    components SerialActiveMessageC;
    components new AMReceiverC(AM_SENSORMSG);
    components new SerialAMSenderC(AM_SENSORMSG) as SerialSender;
    components LedsC;

    BaseStationC.Boot -> MainC;
    BaseStationC.AMControl -> ActiveMessageC;
    BaseStationC.SerialControl -> SerialActiveMessageC;
    BaseStationC.Receive -> AMReceiverC;
    BaseStationC.SerialSend -> SerialSender;
    BaseStationC.Packet -> SerialSender;
    BaseStationC.Leds -> LedsC;
}
