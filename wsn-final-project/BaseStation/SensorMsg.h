#ifndef SENSOR_MSG_H
#define SENSOR_MSG_H

typedef nx_struct SensorMsg {
    nx_uint16_t nodeId;
    nx_uint16_t seqNum;
    nx_uint16_t temperature;
    nx_uint16_t battery;
} SensorMsg;

enum {
    AM_SENSORMSG = 6,
};

#endif
