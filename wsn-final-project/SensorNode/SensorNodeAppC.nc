#include "WSNMsg.h"

configuration SensorNodeAppC { }
implementation {
  components SensorNodeC;
  components MainC;
  components ActiveMessageC;
  components new AMSenderC(AM_SENSORMSG)   as SensorSender;
  components new AMSenderC(AM_REPLYMSG)    as ReplySender;
  components new AMReceiverC(AM_CMDMSG)    as CmdReceiver;
  components new TimerMilliC()             as SensorTimer;
  components LedsC;
  components CC2420ActiveMessageC;

  SensorNodeC.Boot        -> MainC;
  SensorNodeC.RadioControl -> ActiveMessageC;
  SensorNodeC.SensorSend  -> SensorSender;
  SensorNodeC.ReplySend   -> ReplySender;
  SensorNodeC.CmdReceive  -> CmdReceiver;
  SensorNodeC.SensorTimer -> SensorTimer;
  SensorNodeC.Leds        -> LedsC;
  SensorNodeC.AMPacket    -> ActiveMessageC;
  SensorNodeC.Packet      -> ActiveMessageC;
  SensorNodeC.CC2420Packet -> CC2420ActiveMessageC;

  components new SensirionSht11C() as TempHumSensor;
  components new VoltageC()        as BatterySensor;

  SensorNodeC.Temperature -> TempHumSensor.Temperature;
  SensorNodeC.Humidity    -> TempHumSensor.Humidity;
  SensorNodeC.Voltage     -> BatterySensor;
}
