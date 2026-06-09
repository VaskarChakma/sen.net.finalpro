#include "WSNMsg.h"
#include "Timer.h"
#include "CC2420.h"

module SensorNodeC {
    uses interface Boot;
    uses interface Timer<TMilli> as SensorTimer;
    uses interface Timer<TMilli> as UptimeTimer;
    uses interface AMSend as SensorSend;
    uses interface AMSend as ReplySend;
    uses interface Receive as CmdReceive;
    uses interface SplitControl as AMControl;
    uses interface Leds;
    uses interface Read<uint16_t> as Temperature;
    uses interface Read<uint16_t> as Voltage;
    uses interface Packet;
    uses interface AMPacket;
    uses interface CC2420Packet;
}

implementation {
    /* ── State ── */
    message_t sensorPkt;
    message_t replyPkt;
    bool sensorBusy = FALSE;
    bool replyBusy  = FALSE;
    uint8_t ledState = 0;

    uint16_t seqNum   = 0;
    uint16_t cmdSeqPending = 0;
    uint8_t  cmdTypePending = 0;
    uint16_t tempVal  = 0;
    uint16_t battVal  = 0;
    uint32_t uptimeMs = 0;

    /* ── Packet stats ── */
    uint16_t numTx     = 0;
    uint16_t numTxFail = 0;
    uint16_t numRx     = 0;

    /* ── PRR tracking ── */
    uint16_t prrTxCount = 0;
    uint16_t prrAckCount = 0;

    /* ── RL agent (Q-learning for TX power control) ── */
    bool     rlEnabled = TRUE;
    /* TX power levels on CC2420: 31=max, 27, 23, 19, 15, 11, 7, 3=min */
    uint8_t  txPowerLevels[8];
    uint8_t  numPowerLevels;
    uint8_t  currentPowerIdx;
    /* Q-table: states=8 power levels, actions=3 (decrease,same,increase) */
    int16_t  qTable[8][3];
    uint8_t  lastAction;
    uint8_t  lastState;

    /* ── Helpers ── */
    void initRL() {
        uint8_t i, j;
        txPowerLevels[0] = 3;
        txPowerLevels[1] = 7;
        txPowerLevels[2] = 11;
        txPowerLevels[3] = 15;
        txPowerLevels[4] = 19;
        txPowerLevels[5] = 23;
        txPowerLevels[6] = 27;
        txPowerLevels[7] = 31;
        numPowerLevels = 8;
        currentPowerIdx = 7; /* start at max */
        for (i = 0; i < 8; i++)
            for (j = 0; j < 3; j++)
                qTable[i][j] = 0;
        lastAction = 1; /* same */
        lastState  = 7;
    }

    /* Choose action: 0=decrease power, 1=stay, 2=increase power */
    uint8_t chooseAction(uint8_t state) {
        uint8_t best = 0;
        uint8_t a;
        for (a = 1; a < 3; a++)
            if (qTable[state][a] > qTable[state][best])
                best = a;
        return best;
    }

    void updateQ(uint8_t s, uint8_t a, int16_t reward, uint8_t sNext) {
        /* Q(s,a) += 0.5 * (reward + 0.9 * max_Q(sNext) - Q(s,a)) */
        int16_t maxNext = qTable[sNext][0];
        uint8_t i;
        for (i = 1; i < 3; i++)
            if (qTable[sNext][i] > maxNext) maxNext = qTable[sNext][i];
        /* integer arithmetic: multiply by 10 to avoid floats */
        qTable[s][a] += (reward * 10 + 9 * maxNext - 10 * qTable[s][a]) / 20;
    }

    void applyTxPower() {
        call CC2420Packet.setPower(&sensorPkt, txPowerLevels[currentPowerIdx]);
        call CC2420Packet.setPower(&replyPkt,  txPowerLevels[currentPowerIdx]);
    }

    void sendReply(uint8_t cmdType, uint16_t cmdSeq, uint32_t val, uint16_t val2) {
        if (!replyBusy) {
            ReplyMsg* r = (ReplyMsg*)(call Packet.getPayload(&replyPkt, sizeof(ReplyMsg)));
            if (r == NULL) return;
            r->nodeId  = TOS_NODE_ID;
            r->cmdType = cmdType;
            r->cmdSeq  = cmdSeq;
            r->value   = val;
            r->value2  = val2;
            applyTxPower();
            if (call ReplySend.send(AM_BROADCAST_ADDR, &replyPkt, sizeof(ReplyMsg)) == SUCCESS) {
                replyBusy = TRUE;
                numTx++;
                call Leds.led1Toggle();
            } else {
                numTxFail++;
            }
        }
    }

    /* ── Boot ── */
    event void Boot.booted() {
        initRL();
        call AMControl.start();
    }

    event void AMControl.startDone(error_t err) {
        if (err == SUCCESS) {
            call Leds.led0On();
            call SensorTimer.startPeriodic(5000);
            call UptimeTimer.startPeriodic(1000);
        } else {
            call AMControl.start();
        }
    }
    event void AMControl.stopDone(error_t err) {}

    /* ── Uptime counter ── */
    event void UptimeTimer.fired() {
        uptimeMs += 1000;
    }

    /* ── Periodic sensor broadcast ── */
    event void SensorTimer.fired() {
        call Temperature.read();
    }

    event void Temperature.readDone(error_t err, uint16_t val) {
        if (err == SUCCESS) tempVal = val;
        call Voltage.read();
    }

    event void Voltage.readDone(error_t err, uint16_t val) {
        if (err == SUCCESS) battVal = val;
        if (!sensorBusy) {
            SensorMsg* s = (SensorMsg*)(call Packet.getPayload(&sensorPkt, sizeof(SensorMsg)));
            if (s == NULL) return;
            s->nodeId      = TOS_NODE_ID;
            s->seqNum      = seqNum++;
            s->temperature = tempVal;
            s->battery     = battVal;
            applyTxPower();
            if (call SensorSend.send(AM_BROADCAST_ADDR, &sensorPkt, sizeof(SensorMsg)) == SUCCESS) {
                sensorBusy = TRUE;
                numTx++;
                prrTxCount++;
                call Leds.led0Toggle();
            } else {
                numTxFail++;
            }
        }
    }

    event void SensorSend.sendDone(message_t* msg, error_t err) {
        sensorBusy = FALSE;
        if (err == SUCCESS) {
            prrAckCount++;
            /* RL update: reward = 1 if ack received at lower power, 0 otherwise */
            if (rlEnabled) {
                int16_t reward = (err == SUCCESS) ? (int16_t)(7 - currentPowerIdx) : -5;
                uint8_t action = chooseAction(currentPowerIdx);
                updateQ(lastState, lastAction, reward, currentPowerIdx);
                lastState  = currentPowerIdx;
                lastAction = action;
                if (action == 0 && currentPowerIdx > 0)
                    currentPowerIdx--;
                else if (action == 2 && currentPowerIdx < numPowerLevels - 1)
                    currentPowerIdx++;
            }
        } else {
            numTxFail++;
            /* penalize and increase power on failure */
            if (rlEnabled) {
                updateQ(lastState, lastAction, -5, currentPowerIdx);
                if (currentPowerIdx < numPowerLevels - 1)
                    currentPowerIdx++;
            }
        }
    }

    event void ReplySend.sendDone(message_t* msg, error_t err) {
        replyBusy = FALSE;
        if (err != SUCCESS) numTxFail++;
    }

    /* ── Command handler ── */
    event message_t* CmdReceive.receive(message_t* msg, void* payload, uint8_t len) {
        if (len == sizeof(CmdMsg)) {
            CmdMsg* c = (CmdMsg*) payload;
            uint8_t  cmd    = c->cmdType;
            uint16_t arg    = c->cmdArg;
            uint16_t cmdSeq = c->seqNum;
            numRx++;

            if (cmd == CMD_GET_LED) {
                sendReply(cmd, cmdSeq, ledState, 0);
            }
            else if (cmd == CMD_SET_LED) {
                if (arg & 1) call Leds.led0On(); else call Leds.led0Off();
                if (arg & 2) call Leds.led1On(); else call Leds.led1Off();
                if (arg & 4) call Leds.led2On(); else call Leds.led2Off();
                ledState = arg & 0x7;
                sendReply(cmd, cmdSeq, ledState, 0);
            }
            else if (cmd == CMD_GET_VOLTAGE) {
                sendReply(cmd, cmdSeq, battVal, 0);
            }
            else if (cmd == CMD_GET_TEMP) {
                sendReply(cmd, cmdSeq, tempVal, 0);
            }
            else if (cmd == CMD_GET_CHANNEL) {
                sendReply(cmd, cmdSeq, CC2420_DEF_CHANNEL, 0);
            }
            else if (cmd == CMD_GET_TXPOWER) {
                sendReply(cmd, cmdSeq, txPowerLevels[currentPowerIdx], 0);
            }
            else if (cmd == CMD_GET_NODEID) {
                sendReply(cmd, cmdSeq, TOS_NODE_ID, 0);
            }
            else if (cmd == CMD_GET_SEQNO) {
                sendReply(cmd, cmdSeq, seqNum, 0);
            }
            else if (cmd == CMD_GET_UPTIME) {
                sendReply(cmd, cmdSeq, uptimeMs, 0);
            }
            else if (cmd == CMD_GET_STATS) {
                sendReply(cmd, cmdSeq, numTx, numTxFail);
            }
            else if (cmd == CMD_SET_CHANNEL) {
                /* channel change not supported at runtime in basic CC2420 */
                sendReply(cmd, cmdSeq, arg, 0);
            }
            else if (cmd == CMD_PING) {
                sendReply(cmd, cmdSeq, TOS_NODE_ID, 0);
            }
            else if (cmd == CMD_GET_PRR) {
                uint16_t prr = (prrTxCount > 0) ? (prrAckCount * 100 / prrTxCount) : 0;
                sendReply(cmd, cmdSeq, prr, prrTxCount);
            }
            else if (cmd == CMD_GET_RL_STATE) {
                sendReply(cmd, cmdSeq, currentPowerIdx, txPowerLevels[currentPowerIdx]);
            }
            else if (cmd == CMD_SET_RL_MODE) {
                rlEnabled = (arg != 0);
                sendReply(cmd, cmdSeq, rlEnabled, 0);
            }
            else if (cmd == CMD_SET_TXPOWER) {
                if (arg < 32) {
                    currentPowerIdx = 7; /* keep index at max as override */
                    txPowerLevels[7] = arg;
                }
                sendReply(cmd, cmdSeq, arg, 0);
            }
            else if (cmd == CMD_RESET_STATS) {
                numTx = 0; numTxFail = 0; numRx = 0;
                prrTxCount = 0; prrAckCount = 0;
                sendReply(cmd, cmdSeq, 0, 0);
            }
        }
        return msg;
    }
}
