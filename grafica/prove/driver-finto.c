/*
 * Driver Vulkan FINTO per la prova di chuwi-gpu-scelta fuori da Android (prove/prova-scelta.sh).
 * Espone il simbolo HMI come un HAL hwvulkan e risponde alle poche funzioni che il servizio
 * usa. Il comportamento si sceglie con variabili d'ambiente (ereditate dal processo figlio):
 *   FINTO_MODO    ok (predefinito) | nessuno | istanza | apertura | crash | blocco
 *   FINTO_VENDOR  produttore del dispositivo in esadecimale (predefinito 8086)
 *   FINTO_NODO    percorso di un finto nodo render: finche' non esiste il driver non trova nessun
 *                 dispositivo (come ANV senza /dev/dri/renderD128: il difetto del Chuwi del 2026-12-03)
 * Non e' un driver: serve solo a controllare che il servizio sappia dire "si" e "no".
 */
#define VK_NO_PROTOTYPES
#include <hardware/hwvulkan.h>
#include <signal.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <vulkan/vulkan.h>

static hwvulkan_dispatch_t istanza_finta = { .magic = HWVULKAN_DISPATCH_MAGIC };
static hwvulkan_dispatch_t fisico_finto = { .magic = HWVULKAN_DISPATCH_MAGIC };

static int modo_e(const char *m)
{
    const char *v = getenv("FINTO_MODO");
    return v && strcmp(v, m) == 0;
}

static VkResult crea_istanza(const VkInstanceCreateInfo *ci, const VkAllocationCallbacks *a, VkInstance *out)
{
    (void)ci;
    (void)a;
    if (modo_e("blocco"))
        for (;;)
            sleep(1);
    if (modo_e("istanza"))
        return VK_ERROR_INITIALIZATION_FAILED;
    *out = (VkInstance)&istanza_finta;
    return VK_SUCCESS;
}

static VkResult enumera(VkInstance i, uint32_t *n, VkPhysicalDevice *d)
{
    const char *nodo = getenv("FINTO_NODO");
    (void)i;
    if (modo_e("nessuno") || (nodo && *nodo && access(nodo, F_OK) != 0)) {
        *n = 0;
        return VK_SUCCESS;
    }
    if (d && *n >= 1)
        d[0] = (VkPhysicalDevice)&fisico_finto;
    if (!d)
        *n = 1;
    return VK_SUCCESS;
}

static void proprieta(VkPhysicalDevice d, VkPhysicalDeviceProperties *p)
{
    const char *v = getenv("FINTO_VENDOR");
    (void)d;
    memset(p, 0, sizeof(*p));
    p->vendorID = v ? (uint32_t)strtoul(v, NULL, 16) : 0x8086;
    p->apiVersion = VK_API_VERSION_1_0;
    strcpy(p->deviceName, "Driver finto");
}

static VkResult estensioni(const char *l, uint32_t *n, VkExtensionProperties *e)
{
    (void)l;
    (void)e;
    *n = 0;
    return VK_SUCCESS;
}

static PFN_vkVoidFunction cerca(VkInstance i, const char *nome)
{
    (void)i;
    if (!strcmp(nome, "vkEnumeratePhysicalDevices"))
        return (PFN_vkVoidFunction)enumera;
    if (!strcmp(nome, "vkGetPhysicalDeviceProperties"))
        return (PFN_vkVoidFunction)proprieta;
    return NULL;
}

static int chiudi(struct hw_device_t *d)
{
    (void)d;
    return 0;
}

static hwvulkan_device_t dispositivo = {
    .common = {
        .tag = HARDWARE_DEVICE_TAG,
        .version = HWVULKAN_DEVICE_API_VERSION_0_1,
        .close = chiudi,
    },
    .EnumerateInstanceExtensionProperties = estensioni,
    .CreateInstance = crea_istanza,
    .GetInstanceProcAddr = cerca,
};

static int apri(const struct hw_module_t *m, const char *id, struct hw_device_t **out)
{
    (void)id;
    if (modo_e("apertura"))
        return -1;
    if (modo_e("crash"))
        raise(SIGSEGV);
    dispositivo.common.module = (struct hw_module_t *)m;
    *out = &dispositivo.common;
    return 0;
}

static struct hw_module_methods_t metodi = { .open = apri };

__attribute__((visibility("default"))) hwvulkan_module_t HAL_MODULE_INFO_SYM = {
    .common = {
        .tag = HARDWARE_MODULE_TAG,
        .module_api_version = HWVULKAN_MODULE_API_VERSION_0_1,
        .hal_api_version = HARDWARE_HAL_API_VERSION,
        .id = HWVULKAN_HARDWARE_MODULE_ID,
        .name = "Driver Vulkan finto (prova)",
        .author = "CHUWI-ANDROID",
        .methods = &metodi,
    },
};
