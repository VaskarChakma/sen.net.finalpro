#ifndef WSN_MSG_H
#define WSN_MSG_H

/* ── Periodic sensor broadcast (same as HW2) ── */
typedef nx_struct SensorMsg {
    nx_uint16_t nodeId;
    nx_uint16_t seqNum;
    nx_uint16_t temperature;
    nx_uint16_t battery;
} SensorMsg;

/* ── Command packet: Base Station → Nodes (broadcast) ── */
typedef nx_struct CmdMsg {
    nx_uint8_t  cmdType;   /* command code, see CMD_* below */
    nx_uint16_t cmdArg;    /* argument (e.g. LED value for set-led) */
    nx_uint16_t seqNum;    /* command sequence number */
} CmdMsg;

/* ── Reply packet: Node → Base Station (unicast) ── */
typedef nx_struct ReplyMsg {
    nx_uint16_t nodeId;
    nx_uint8_t  cmdType;   /* which command this is a reply to */
    nx_uint16_t cmdSeq;    /* command sequence number echoed back */
    nx_uint32_t value;     /* returned value */
    nx_uint16_t value2;    /* second value if needed (e.g. stats) */
} ReplyMsg;

/* ── AM type IDs ── */
enum {
    AM_SENSORMSG = 6,
    AM_CMDMSG    = 7,
    AM_REPLYMSG  = 8,
};

/* ── Command codes ── */
enum {
    CMD_GET_LED      = 1,
    CMD_SET_LED      = 2,
    CMD_GET_VOLTAGE  = 3,
    CMD_GET_TEMP     = 4,
    CMD_GET_CHANNEL  = 5,
    CMD_GET_TXPOWER  = 6,
    CMD_GET_NODEID   = 7,
    CMD_GET_SEQNO    = 8,
    CMD_GET_UPTIME   = 9,
    CMD_GET_STATS    = 10,
    CMD_SET_CHANNEL  = 11,
    CMD_PING         = 12,
    CMD_GET_PRR      = 13,
    CMD_GET_RL_STATE = 14,
    CMD_SET_RL_MODE  = 15,
    CMD_SET_TXPOWER  = 16,
    CMD_RESET_STATS  = 17,
};

#endif
