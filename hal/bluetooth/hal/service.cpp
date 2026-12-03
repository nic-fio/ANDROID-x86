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

// CHUWI-ANDROID: derivato da hardware/interfaces/bluetooth/aidl/default (AOSP). Differenze:
//  - il servizio si registra solo quando il kernel ha pronto un adattatore: senza adattatore lo stack
//    di Android resta in attesa del servizio (nessun errore, nessun riavvio a ciclo) e parte da solo
//    appena l'adattatore compare (chiavetta USB collegata dopo l'avvio);
//  - due thread binder (principale + uno) invece di uno solo: cosi' i messaggi di chiusura e la
//    notifica di morte del client arrivano anche mentre initialize() aspetta.

#define LOG_TAG "aidl.android.hardware.bluetooth.service.default"

#include <android/binder_manager.h>
#include <android/binder_process.h>
#include <log/log.h>
#include <unistd.h>

#include "BluetoothHci.h"
#include "net_bluetooth_mgmt.h"

using ::aidl::android::hardware::bluetooth::hal::IBluetoothHci_addService;
using ::aidl::android::hardware::bluetooth::impl::BluetoothHci;
using ::aidl::android::hardware::bluetooth::impl::NetBluetoothMgmt;

int main(int /* argc */, char** /* argv */) {
    ALOGI("Bluetooth HAL starting");

    // Se il Bluetooth non e' ancora nel kernel (modulo non caricato) il socket non si apre: si riprova.
    ALOGI("waiting for a bluetooth adapter before registering the service");
    int tentativi = 0;
    while (NetBluetoothMgmt::waitAnyAdapter(-1) < 0) {
        if (tentativi++ == 0) ALOGW("bluetooth not available in the kernel yet, retrying");
        sleep(5);
    }
    ALOGI("bluetooth adapter present, registering the service");

    if (!ABinderProcess_setThreadPoolMaxThreadCount(1)) {
        ALOGI("failed to set thread pool max thread count");
        return 1;
    }
    ABinderProcess_startThreadPool();

    IBluetoothHci_addService(new BluetoothHci());
    ABinderProcess_joinThreadPool();
    return 0;
}
