#include "SensoriHal.h"

#include <android-base/logging.h>
#include <time.h>

#include <algorithm>
#include <chrono>

#include "DrmPannello.h"

using ::aidl::android::hardware::common::fmq::MQDescriptor;
using ::aidl::android::hardware::common::fmq::SynchronizedReadWrite;
using ::android::OK;
using ::android::hardware::EventFlag;
using ::ndk::ScopedAStatus;
using namespace chuwi::sensori;

namespace aidl::android::hardware::sensors {

namespace {

constexpr int32_t kMaxDelayUs = 1000 * 1000;

SensorInfo costruisciInfo(const SensoreDescr& d, int32_t handle) {
    SensorInfo i;
    i.sensorHandle = handle;
    i.vendor = "CHUWI-ANDROID";
    i.version = 1;
    i.typeAsString = "";
    i.maxDelayUs = kMaxDelayUs;
    i.fifoReservedEventCount = 0;
    i.fifoMaxEventCount = 0;
    i.requiredPermission = "";
    switch (d.tipo) {
        case Tipo::Accelerometro:
            i.name = "IIO " + d.nome + " Accelerometer";
            i.type = SensorType::ACCELEROMETER;
            i.maxRange = 78.4f;  // 8 g in m/s^2 (campo informativo)
            i.resolution = d.simulato ? 0.001f : static_cast<float>(d.scala[0] > 0 ? d.scala[0] : 0.01);
            i.power = 0.1f;
            i.minDelayUs = 20 * 1000;
            i.flags = 0;  // modo continuo
            break;
        case Tipo::Giroscopio:
            i.name = "IIO " + d.nome + " Gyroscope";
            i.type = SensorType::GYROSCOPE;
            i.maxRange = 34.9f;  // 2000 gradi/s in rad/s
            i.resolution = static_cast<float>(d.scala[0] > 0 ? d.scala[0] : 0.001);
            i.power = 0.5f;
            i.minDelayUs = 20 * 1000;
            i.flags = 0;
            break;
        case Tipo::Luce:
            i.name = "IIO " + d.nome + " Light";
            i.type = SensorType::LIGHT;
            i.maxRange = 100000.0f;  // lux
            i.resolution = 1.0f;
            i.power = 0.05f;
            i.minDelayUs = 200 * 1000;
            i.flags = static_cast<uint32_t>(SensorInfo::SENSOR_FLAG_BITS_ON_CHANGE_MODE);
            break;
    }
    return i;
}

}  // namespace

SensoriHal::SensoriHal(std::vector<SensoreDescr> sensori, const Proprieta& prop) : mProp(prop) {
    int32_t handle = 1;
    for (auto& d : sensori) {
        Voce v;
        v.descr = d;
        v.info = costruisciInfo(d, handle++);
        v.periodoNs = v.info.minDelayUs * 1000LL;
        v.lettore = std::make_unique<Lettore>(d, prop);
        mVoci.push_back(std::move(v));
    }
    mThread = std::thread([this] { ciclo(); });
}

SensoriHal::~SensoriHal() {
    {
        std::lock_guard<std::mutex> lk(mMutex);
        mFine = true;
    }
    mCv.notify_all();
    mThread.join();
    if (mFlagCoda) EventFlag::deleteEventFlag(&mFlagCoda);
}

int64_t SensoriHal::adesso() {
    timespec t;
    clock_gettime(CLOCK_BOOTTIME, &t);
    return t.tv_sec * 1000000000LL + t.tv_nsec;
}

void SensoriHal::aggiornaMatrici(bool forza, bool soloAttivi) {
    const int64_t ora = adesso();
    // Il pannello si rilegge da DRM all'accensione e poi al piu' ogni 10 s (aprire /dev/dri costa).
    if (forza || ora - mUltimaLetturaDrmNs > 10LL * 1000000000LL) {
        mRotazioneDrm = rotazioneDaDrm();
        mUltimaLetturaDrmNs = ora;
    }
    mUltimaConfigNs = ora;
    for (auto& v : mVoci) {
        if (v.descr.tipo == Tipo::Luce || (soloAttivi && !v.attivo)) continue;
        std::string origineRot, origineMat;
        const int rot = rotazioneSchermo(mProp, [this] { return mRotazioneDrm; }, &origineRot);
        const Matrice nuova = matriceFinale(v.descr, mProp, rot, &origineMat);
        if (forza || !(nuova == v.matrice)) {
            LOG(INFO) << v.info.name << ": matrice totale [" << nuova.testo() << "] (" << origineMat
                      << "); rotazione schermo " << rot << " da " << origineRot;
        }
        v.matrice = nuova;
    }
}

ScopedAStatus SensoriHal::activate(int32_t in_sensorHandle, bool in_enabled) {
    std::lock_guard<std::mutex> lk(mMutex);
    if (in_sensorHandle < 1 || in_sensorHandle > static_cast<int32_t>(mVoci.size()))
        return ScopedAStatus::fromExceptionCode(EX_ILLEGAL_ARGUMENT);
    Voce& v = mVoci[in_sensorHandle - 1];
    if (in_enabled && !v.attivo) {
        v.attivo = true;
        aggiornaMatrici(true, true);  // matrice e pannello riletti a ogni accensione
        v.ultimoNs = 0;               // primo campione subito
        v.haUltimaLuce = false;
    }
    v.attivo = in_enabled;
    mCv.notify_all();
    return ScopedAStatus::ok();
}

ScopedAStatus SensoriHal::batch(int32_t in_sensorHandle, int64_t in_samplingPeriodNs, int64_t) {
    std::lock_guard<std::mutex> lk(mMutex);
    if (in_sensorHandle < 1 || in_sensorHandle > static_cast<int32_t>(mVoci.size()))
        return ScopedAStatus::fromExceptionCode(EX_ILLEGAL_ARGUMENT);
    Voce& v = mVoci[in_sensorHandle - 1];
    v.periodoNs = std::clamp<int64_t>(in_samplingPeriodNs, v.info.minDelayUs * 1000LL, v.info.maxDelayUs * 1000LL);
    mCv.notify_all();
    return ScopedAStatus::ok();
}

ScopedAStatus SensoriHal::configDirectReport(int32_t, int32_t, ISensors::RateLevel, int32_t* _aidl_return) {
    *_aidl_return = EX_UNSUPPORTED_OPERATION;
    return ScopedAStatus::fromExceptionCode(EX_UNSUPPORTED_OPERATION);
}

ScopedAStatus SensoriHal::flush(int32_t in_sensorHandle) {
    std::lock_guard<std::mutex> lk(mMutex);
    if (in_sensorHandle < 1 || in_sensorHandle > static_cast<int32_t>(mVoci.size()))
        return ScopedAStatus::fromExceptionCode(EX_ILLEGAL_ARGUMENT);
    Voce& v = mVoci[in_sensorHandle - 1];
    if (!v.attivo) return ScopedAStatus::fromExceptionCode(EX_ILLEGAL_ARGUMENT);
    Event ev;
    ev.sensorHandle = v.info.sensorHandle;
    ev.sensorType = SensorType::META_DATA;
    ev.timestamp = 0;
    Event::EventPayload::MetaData meta = {.what = Event::EventPayload::MetaData::MetaDataEventType::META_DATA_FLUSH_COMPLETE};
    ev.payload.set<Event::EventPayload::Tag::meta>(meta);
    scrivi({ev});
    return ScopedAStatus::ok();
}

ScopedAStatus SensoriHal::getSensorsList(std::vector<SensorInfo>* _aidl_return) {
    std::lock_guard<std::mutex> lk(mMutex);
    for (const auto& v : mVoci) _aidl_return->push_back(v.info);
    return ScopedAStatus::ok();
}

ScopedAStatus SensoriHal::initialize(const MQDescriptor<Event, SynchronizedReadWrite>& in_eventQueueDescriptor,
                                     const MQDescriptor<int32_t, SynchronizedReadWrite>& in_wakeLockDescriptor,
                                     const std::shared_ptr<ISensorsCallback>& in_sensorsCallback) {
    LOG(INFO) << "initialize: " << mVoci.size() << " sensori";
    std::lock_guard<std::mutex> lk(mMutex);
    for (auto& v : mVoci) v.attivo = false;
    mCallback = in_sensorsCallback;

    mCodaEventi = std::make_unique<::android::AidlMessageQueue<Event, SynchronizedReadWrite>>(in_eventQueueDescriptor,
                                                                                              true /* resetPointers */);
    if (mFlagCoda) {
        EventFlag::deleteEventFlag(&mFlagCoda);
        mFlagCoda = nullptr;
    }
    ScopedAStatus esito = ScopedAStatus::ok();
    if (EventFlag::createEventFlag(mCodaEventi->getEventFlagWord(), &mFlagCoda) != OK) {
        esito = ScopedAStatus::fromExceptionCode(EX_ILLEGAL_ARGUMENT);
    }
    // La coda dei wake lock va creata (il framework la passa) ma non serve leggerla: nessun sensore e'
    // di tipo wake-up, quindi nessun wake lock da tenere.
    mCodaWakeLock = std::make_unique<::android::AidlMessageQueue<int32_t, SynchronizedReadWrite>>(
            in_wakeLockDescriptor, true /* resetPointers */);
    if (!mCallback || !mCodaEventi || !mCodaWakeLock || mFlagCoda == nullptr)
        esito = ScopedAStatus::fromExceptionCode(EX_ILLEGAL_ARGUMENT);
    return esito;
}

ScopedAStatus SensoriHal::injectSensorData(const Event& in_event) {
    if (in_event.sensorType == SensorType::ADDITIONAL_INFO) return ScopedAStatus::ok();
    return ScopedAStatus::fromExceptionCode(EX_UNSUPPORTED_OPERATION);
}

ScopedAStatus SensoriHal::registerDirectChannel(const ISensors::SharedMemInfo&, int32_t* _aidl_return) {
    *_aidl_return = EX_UNSUPPORTED_OPERATION;
    return ScopedAStatus::fromExceptionCode(EX_UNSUPPORTED_OPERATION);
}

ScopedAStatus SensoriHal::setOperationMode(ISensors::OperationMode in_mode) {
    if (in_mode == ISensors::OperationMode::NORMAL) return ScopedAStatus::ok();
    return ScopedAStatus::fromExceptionCode(EX_UNSUPPORTED_OPERATION);
}

ScopedAStatus SensoriHal::unregisterDirectChannel(int32_t) {
    return ScopedAStatus::fromExceptionCode(EX_UNSUPPORTED_OPERATION);
}

void SensoriHal::scrivi(const std::vector<Event>& eventi) {
    if (eventi.empty() || !mCodaEventi) return;
    if (mCodaEventi->write(eventi.data(), eventi.size())) {
        if (mFlagCoda) mFlagCoda->wake(static_cast<uint32_t>(BnSensors::EVENT_QUEUE_FLAG_BITS_READ_AND_PROCESS));
    }
}

void SensoriHal::ciclo() {
    std::unique_lock<std::mutex> lk(mMutex);
    while (!mFine) {
        int64_t ora = adesso();
        int64_t prossimo = INT64_MAX;
        std::vector<Event> eventi;
        bool qualcunoAttivo = false;
        for (const auto& v : mVoci) qualcunoAttivo = qualcunoAttivo || v.attivo;
        if (qualcunoAttivo && ora - mUltimaConfigNs > 2LL * 1000000000LL) aggiornaMatrici(false, true);
        for (auto& v : mVoci) {
            if (!v.attivo) continue;
            int64_t scadenza = v.ultimoNs + v.periodoNs;
            if (ora >= scadenza) {
                v.ultimoNs = ora;
                scadenza = ora + v.periodoNs;
                Event ev;
                ev.sensorHandle = v.info.sensorHandle;
                ev.sensorType = v.info.type;
                ev.timestamp = ora;
                if (v.descr.tipo == Tipo::Luce) {
                    float lux;
                    if (v.lettore->leggiLuce(&lux) && (!v.haUltimaLuce || lux != v.ultimaLuce)) {
                        v.haUltimaLuce = true;
                        v.ultimaLuce = lux;
                        ev.payload.set<Event::EventPayload::Tag::scalar>(lux);
                        eventi.push_back(ev);
                    }
                } else {
                    Vec3 g;
                    if (v.lettore->leggiVettore(&g)) {
                        Vec3 n = v.matrice.applica(g);
                        Event::EventPayload::Vec3 vec = {.x = static_cast<float>(n.x),
                                                         .y = static_cast<float>(n.y),
                                                         .z = static_cast<float>(n.z),
                                                         .status = SensorStatus::ACCURACY_HIGH};
                        ev.payload.set<Event::EventPayload::Tag::vec3>(vec);
                        eventi.push_back(ev);
                    }
                }
            }
            prossimo = std::min(prossimo, scadenza);
        }
        scrivi(eventi);
        if (qualcunoAttivo) prossimo = std::min<int64_t>(prossimo, mUltimaConfigNs + 2LL * 1000000000LL);
        if (prossimo == INT64_MAX) {
            mCv.wait(lk);
        } else {
            int64_t attesa = prossimo - adesso();
            if (attesa > 0) mCv.wait_for(lk, std::chrono::nanoseconds(attesa));
        }
    }
}

}  // namespace aidl::android::hardware::sensors
