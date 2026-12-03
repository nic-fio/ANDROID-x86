/*
 * Copyright 2022 The Android Open Source Project
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

// CHUWI-ANDROID: derivato da hardware/interfaces/bluetooth/aidl/default (AOSP). Vedi net_bluetooth_mgmt.h.

#define LOG_TAG "android.hardware.bluetooth.service.default"

#include "net_bluetooth_mgmt.h"

#include <fcntl.h>
#include <log/log.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>

#include <cerrno>
#include <chrono>
#include <cstdint>
#include <cstdlib>
#include <cstring>
#include <thread>

// Definitions imported from <linux/net/bluetooth/bluetooth.h>
#define BTPROTO_HCI 1

// Definitions imported from <linux/net/bluetooth/hci_sock.h>
#define HCI_CHANNEL_USER 1
#define HCI_CHANNEL_CONTROL 3
#define HCI_DEV_NONE 0xffff

struct sockaddr_hci {
    sa_family_t hci_family;
    unsigned short hci_dev;
    unsigned short hci_channel;
};

// Definitions imported from <linux/net/bluetooth/mgmt.h>
#define MGMT_OP_READ_INDEX_LIST 0x0003
#define MGMT_OP_READ_UNCONF_INDEX_LIST 0x0036
#define MGMT_EV_CMD_COMPLETE 0x0001
#define MGMT_EV_INDEX_ADDED 0x0004
#define MGMT_EV_UNCONF_INDEX_ADDED 0x001d
#define MGMT_STATUS_SUCCESS 0x00
#define MGMT_PKT_SIZE_MAX 1024
#define MGMT_INDEX_NONE 0xFFFF

struct mgmt_pkt {
    uint16_t opcode;
    uint16_t index;
    uint16_t len;
    uint8_t data[MGMT_PKT_SIZE_MAX];
} __attribute__((packed));

// Evento "command complete": opcode del comando, stato, poi la risposta (qui: num_controllers + index[]).
struct mgmt_ev_read_index_list {
    uint16_t opcode;
    uint8_t status;
    uint16_t num_controllers;
    uint16_t index[];
} __attribute__((packed));

// Definitions imported from <linux/rfkill.h>
#define RFKILL_STATE_SOFT_BLOCKED 0
#define RFKILL_STATE_UNBLOCKED 1
#define RFKILL_STATE_HARD_BLOCKED 2

#define RFKILL_TYPE_BLUETOOTH 2

#define RFKILL_OP_ADD 0
#define RFKILL_OP_CHANGE 2

struct rfkill_event {
    uint32_t idx;
    uint8_t type;
    uint8_t op;
    uint8_t soft;
    uint8_t hard;
} __attribute__((packed));

namespace aidl::android::hardware::bluetooth::impl {

namespace {

using Clock = std::chrono::steady_clock;

// Sceglie l'indice voluto, altrimenti il piu' piccolo fra quelli >= wanted; -1 se nessuno.
int pickIndex(const uint16_t* index, int n, int wanted) {
    int best = -1;
    for (int i = 0; i < n; i++) {
        if (index[i] == wanted) return index[i];
        if (index[i] >= wanted && (best < 0 || index[i] < best)) best = index[i];
    }
    return best;
}

bool sendMgmtCommand(int fd, uint16_t opcode) {
    struct mgmt_pkt cmd = {
            .opcode = opcode,
            .index = MGMT_INDEX_NONE,
            .len = 0,
    };
    if (write(fd, &cmd, 6) != 6) {
        ALOGE("error writing mgmt command 0x%04x: %s", opcode, strerror(errno));
        return false;
    }
    return true;
}

}  // namespace

int NetBluetoothMgmt::waitAnyAdapter(int timeout_ms, const std::atomic<bool>* annulla) {
    return NetBluetoothMgmt().openHci(-1, timeout_ms, annulla) < 0 ? -1 : 0;
}

int NetBluetoothMgmt::openRfkill() {
    int fd = open("/dev/rfkill", O_RDWR);
    if (fd < 0) {
        ALOGE("unable to open /dev/rfkill: %s", strerror(errno));
        return -1;
    }

    if (fcntl(fd, F_SETFL, O_NONBLOCK) < 0) {
        ALOGE("unable to set rfkill control device to non-blocking: %s", strerror(errno));
        ::close(fd);
        return -1;
    }

    for (;;) {
        struct rfkill_event event{};
        ssize_t res = read(fd, &event, sizeof(event));
        if (res < 0) {
            ALOGE("error reading rfkill events: %s", strerror(errno));
            break;
        }

        ALOGI("index:%d type:%d op:%d", event.idx, event.type, event.op);

        if (event.op == RFKILL_OP_ADD && event.type == RFKILL_TYPE_BLUETOOTH) {
            rfkill_bt_index_ = event.idx;
            rfkill_fd_ = fd;
            return 0;
        }
    }

    ::close(fd);
    return -1;
}

// Block or unblock Bluetooth.
int NetBluetoothMgmt::rfkill(int block) {
    if (rfkill_fd_ == -1) {
        openRfkill();
    }

    if (rfkill_fd_ == -1) {
        ALOGE("rfkill unavailable");
        return -1;
    }

    struct rfkill_event event = {
            .idx = static_cast<uint32_t>(rfkill_bt_index_),
            .type = RFKILL_TYPE_BLUETOOTH,
            .op = RFKILL_OP_CHANGE,
            .soft = static_cast<uint8_t>(block),
            .hard = 0,
    };

    int res = write(rfkill_fd_, &event, sizeof(event));
    if (res < 0) {
        ALOGE("error writing rfkill command: %s", strerror(errno));
        return -1;
    }

    return 0;
}

// hci_interface < 0: si vuole solo sapere che esiste un adattatore pronto (nessun canale utente aperto).
int NetBluetoothMgmt::openHci(int hci_interface, int timeout_ms, const std::atomic<bool>* annulla) {
    const bool solo_attesa = hci_interface < 0;
    if (solo_attesa) hci_interface = 0;
    ALOGI("%s hci interface %d", solo_attesa ? "waiting for" : "opening", hci_interface);

    // Unblock Bluetooth (se la radio e' bloccata da rfkill il kernel rifiuta di aprire l'adattatore).
    if (!solo_attesa) rfkill(0);

    // Canale di controllo del kernel: si chiede l'elenco dei controller. Un controller compare qui solo
    // a setup finito (firmware compreso, caricato dal kernel); quelli "non configurati" stanno nel loro
    // elenco. Poi si ascoltano gli eventi di nuovo controller.
    struct sockaddr_hci ctl_addr = {
            .hci_family = AF_BLUETOOTH,
            .hci_dev = HCI_DEV_NONE,
            .hci_channel = HCI_CHANNEL_CONTROL,
    };
    int ctl = socket(PF_BLUETOOTH, SOCK_RAW, BTPROTO_HCI);
    if (ctl < 0) {
        ALOGE("unable to open raw bluetooth socket: %s", strerror(errno));
        return -1;
    }
    if (bind(ctl, (struct sockaddr*)&ctl_addr, sizeof(ctl_addr)) < 0) {
        ALOGE("unable to bind bluetooth control channel: %s", strerror(errno));
        ::close(ctl);
        return -1;
    }

    const auto fine = Clock::now() + std::chrono::milliseconds(timeout_ms < 0 ? 0 : timeout_ms);
    int hci = -1;
    bool richiedi = true;
    while (hci < 0) {
        if (annulla && annulla->load()) {
            ALOGI("wait for hci interface %d cancelled", hci_interface);
            break;
        }
        if (richiedi) {
            if (!sendMgmtCommand(ctl, MGMT_OP_READ_INDEX_LIST) ||
                !sendMgmtCommand(ctl, MGMT_OP_READ_UNCONF_INDEX_LIST)) {
                break;
            }
            richiedi = false;
        }

        // Fette di 500 ms: fra l'una e l'altra si controlla l'annullamento e il tempo massimo, e si
        // rifanno le richieste (nel caso un evento fosse sfuggito).
        struct pollfd pfd = {.fd = ctl, .events = POLLIN};
        int r = poll(&pfd, 1, 500);
        if (r < 0) {
            if (errno == EINTR || errno == EAGAIN) continue;
            ALOGE("poll error: %s", strerror(errno));
            break;
        }
        if (r == 0 || (pfd.revents & POLLIN) == 0) {
            if (timeout_ms >= 0 && Clock::now() >= fine) {
                ALOGE("hci interface %d not found within %d ms", hci_interface, timeout_ms);
                break;
            }
            richiedi = true;
            continue;
        }

        struct mgmt_pkt ev{};
        ssize_t n = read(ctl, &ev, sizeof(ev));
        if (n < 0) {
            ALOGE("error reading mgmt event: %s", strerror(errno));
            break;
        }
        if (n < 6) continue;

        if (ev.opcode == MGMT_EV_CMD_COMPLETE && ev.len >= sizeof(mgmt_ev_read_index_list)) {
            const auto* data = reinterpret_cast<const mgmt_ev_read_index_list*>(ev.data);
            if ((data->opcode == MGMT_OP_READ_INDEX_LIST ||
                 data->opcode == MGMT_OP_READ_UNCONF_INDEX_LIST) &&
                data->status == MGMT_STATUS_SUCCESS &&
                ev.len >= sizeof(mgmt_ev_read_index_list) + data->num_controllers * sizeof(uint16_t)) {
                // Prefer the exact hci_interface, otherwise accept a larger one.
                int scelto = pickIndex(data->index, data->num_controllers, hci_interface);
                if (scelto >= 0) {
                    ALOGI("hci interface %d found", scelto);
                    hci = scelto;
                }
            }
        } else if ((ev.opcode == MGMT_EV_INDEX_ADDED || ev.opcode == MGMT_EV_UNCONF_INDEX_ADDED) &&
                   ev.index != MGMT_INDEX_NONE && ev.index >= hci_interface) {
            ALOGI("hci interface %d added", ev.index);
            hci = ev.index;
        }
    }
    ::close(ctl);
    if (hci < 0) {
        ALOGE("hci interface %d not found", hci_interface);
        return -1;
    }
    if (solo_attesa) return 0;

    // Open the raw HCI socket and bind it to the user channel. Il kernel risponde EBUSY finche' il
    // controller e' in setup o in configurazione: si riprova per qualche secondo.
    for (int tentativo = 0; tentativo < 25; tentativo++) {
        if (annulla && annulla->load()) return -1;
        int fd = socket(AF_BLUETOOTH, SOCK_RAW, BTPROTO_HCI);
        if (fd < 0) {
            ALOGE("unable to open raw bluetooth socket: %s", strerror(errno));
            return -1;
        }
        struct sockaddr_hci hci_addr = {
                .hci_family = AF_BLUETOOTH,
                .hci_dev = static_cast<uint16_t>(hci),
                .hci_channel = HCI_CHANNEL_USER,
        };
        if (bind(fd, (struct sockaddr*)&hci_addr, sizeof(hci_addr)) == 0) {
            ALOGI("hci interface %d ready", hci);
            bt_fd_ = fd;
            return fd;
        }
        int err = errno;
        ::close(fd);
        if (err != EBUSY) {
            ALOGE("unable to bind bluetooth user channel: %s", strerror(err));
            return -1;
        }
        ALOGI("hci interface %d busy, retrying", hci);
        std::this_thread::sleep_for(std::chrono::milliseconds(200));
    }
    ALOGE("unable to bind bluetooth user channel: still busy");
    return -1;
}

void NetBluetoothMgmt::closeHci() {
    if (bt_fd_ != -1) {
        ::close(bt_fd_);
        bt_fd_ = -1;
    }

    // Block Bluetooth.
    rfkill(1);
}

}  // namespace aidl::android::hardware::bluetooth::impl
