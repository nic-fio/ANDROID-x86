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

// CHUWI-ANDROID: derivato da hardware/interfaces/bluetooth/aidl/default (AOSP). Vedi BluetoothHci.h.

#define LOG_TAG "android.hardware.bluetooth.service.default"

#include "BluetoothHci.h"

#include <stdlib.h>

#include <thread>

#include "log/log.h"

using namespace ::android::hardware::bluetooth::hci;
using namespace ::android::hardware::bluetooth::async;
using aidl::android::hardware::bluetooth::hal::Status;

namespace aidl::android::hardware::bluetooth::impl {

// Quanto aspetta un adattatore dopo initialize(). Il servizio si registra solo quando un adattatore
// esiste gia' (service.cpp), quindi l'attesa serve solo dopo uno scollegamento: se scade, lo stack
// riceve un errore e il suo gestore riprova con attese crescenti.
static constexpr int kAttesaAdattatoreMs = 10000;

void BluetoothHci::closeSession() {
    mFdWatcher.StopWatchingFileDescriptors();

    if (management_) {
        management_->closeHci();
        management_.reset();
    }
    mFd = -1;
}

void BluetoothHci::initialize(const std::shared_ptr<hal::IBluetoothHciCallbacks>& cb) {
    ALOGI(__func__);

    if (cb == nullptr) {
        ALOGE("cb == nullptr! -> Unable to call initializationComplete(ERR)");
        abort();
    }

    // Se un initialize precedente e' ancora in attesa dell'adattatore (il suo client e' morto o e'
    // stato riavviato) lo si ferma e si aspetta che finisca.
    mAnnulla = true;
    std::lock_guard<std::mutex> init(mInitMutex);
    mAnnulla = false;

    bool sessione_vecchia = false;
    {
        std::lock_guard<std::mutex> guard(mStateMutex);
        if (mState == HalState::ONE_CLIENT) {
            // Il client precedente e' sparito senza close() (processo Bluetooth riavviato): la sessione
            // e' sua, non c'e' nessun altro client. L'originale rispondeva ALREADY_INITIALIZED e lo stack
            // si fermava per sempre.
            ALOGW("initialize: previous client gone without close, resetting");
            sessione_vecchia = true;
            mState = HalState::CLOSING;
        } else if (mState != HalState::READY) {
            ALOGE("initialize: Unexpected State %d", static_cast<int>(mState));
        }
    }
    if (sessione_vecchia) {
        closeSession();
        std::lock_guard<std::mutex> guard(mStateMutex);
        mH4 = nullptr;
    }
    {
        std::lock_guard<std::mutex> guard(mStateMutex);
        mState = HalState::INITIALIZING;
    }

    mCb = cb;
    management_.reset(new NetBluetoothMgmt);
    mFd = management_->openHci(0, kAttesaAdattatoreMs, &mAnnulla);
    if (mFd < 0 || mAnnulla) {
        ALOGE("Unable to open Linux interface");
        closeSession();
        {
            std::lock_guard<std::mutex> guard(mStateMutex);
            mState = HalState::READY;
        }
        if (!mAnnulla) {
            cb->initializationComplete(Status::UNABLE_TO_OPEN_INTERFACE);
        }
        return;
    }

    mH4 = std::make_shared<H4Sicuro>(
            mFd,
            [](const std::vector<uint8_t>& raw_command) {
                ALOGE("Unexpected command from the controller (%d bytes), discarded",
                      static_cast<int>(raw_command.size()));
            },
            [this](const std::vector<uint8_t>& raw_acl) { mCb->aclDataReceived(raw_acl); },
            [this](const std::vector<uint8_t>& raw_sco) { mCb->scoDataReceived(raw_sco); },
            [this](const std::vector<uint8_t>& raw_event) { mCb->hciEventReceived(raw_event); },
            [this](const std::vector<uint8_t>& raw_iso) { mCb->isoDataReceived(raw_iso); },
            [this]() {});  // non usata: la lettura e' di H4Sicuro::leggi, che segnala la sparizione
    mFdWatcher.WatchFdForNonBlockingReads(mFd, [this](int fd) {
        if (!mH4->leggi(fd)) controllerSparito();
    });

    {
        std::lock_guard<std::mutex> guard(mStateMutex);
        mState = HalState::ONE_CLIENT;
    }
    ALOGI("initialization complete");
    mCb->initializationComplete(Status::SUCCESS);
}

// Il kernel chiude il canale utente (EPIPE o fine del flusso) quando il controller viene
// rimosso: succede, ad esempio, quando btusb lo ri-registra al risveglio da sospensione (nuovo hciN,
// firmware ricaricato). L'interfaccia AIDL non ha un modo per dire "controller perso" (le callback
// sono solo initializationComplete e i pacchetti): lo stato dello stack (controller gia' inizializzato,
// handle, connessioni) non e' comunque valido per il controller nuovo. L'unico segnale previsto e'
// quindi la fine del servizio: il death recipient dello stack termina il suo processo, che
// system_server riavvia, e initialize() riparte da zero. Qui si chiude in ordine (watcher fermo,
// descrittori chiusi) e si esce con 0, senza abort ne' tombstone; init riavvia il servizio, che
// (service.cpp) si ri-registra solo quando il kernel ha un adattatore pronto, con qualunque indice.
// La chiusura gira in un thread a parte perche' StopWatchingFileDescriptors() fa il join del
// watcher, che e' il thread che ci ha chiamato.
void BluetoothHci::controllerSparito() {
    {
        std::lock_guard<std::mutex> guard(mStateMutex);
        if (mState != HalState::ONE_CLIENT) return;  // gia' in chiusura: ci pensa chi l'ha iniziata
        mState = HalState::CLOSING;
    }
    ALOGW("HCI controller disappeared (re-registered or unplugged): closing, the service will exit");
    std::thread([this]() {
        closeSession();
        ALOGW("closed; exiting so that the stack restarts cleanly and the service reopens the adapter");
        std::_Exit(0);
    }).detach();
}

void BluetoothHci::close() {
    ALOGI(__func__);
    {
        std::lock_guard<std::mutex> guard(mStateMutex);
        if (mState == HalState::INITIALIZING) {
            // initialize() e' ancora in attesa dell'adattatore: lo si ferma, ripulisce da se'.
            mAnnulla = true;
            return;
        }
        if (mState != HalState::ONE_CLIENT) {
            ALOGI("Already closed");
            return;
        }
        mState = HalState::CLOSING;
    }

    closeSession();

    {
        std::lock_guard<std::mutex> guard(mStateMutex);
        mState = HalState::READY;
        mH4 = nullptr;
    }
}

void BluetoothHci::clientDied() {
    ALOGI(__func__);
    close();
}

void BluetoothHci::sendHciCommand(const std::vector<uint8_t>& packet) {
    return send(PacketType::COMMAND, packet);
}

void BluetoothHci::sendAclData(const std::vector<uint8_t>& packet) {
    return send(PacketType::ACL_DATA, packet);
}

void BluetoothHci::sendScoData(const std::vector<uint8_t>& packet) {
    return send(PacketType::SCO_DATA, packet);
}

void BluetoothHci::sendIsoData(const std::vector<uint8_t>& packet) {
    return send(PacketType::ISO_DATA, packet);
}

void BluetoothHci::send(PacketType type, const std::vector<uint8_t>& v) {
    if (v.empty()) {
        ALOGE("Packet is empty, no data was found to be sent");
        return;
    }

    std::lock_guard<std::mutex> guard(mStateMutex);
    if (mH4 == nullptr || mState != HalState::ONE_CLIENT) {
        ALOGE("Illegal State: packet sent while the HAL is not initialized, discarded");
        return;
    }

    mH4->Send(type, v);
}

}  // namespace aidl::android::hardware::bluetooth::impl
