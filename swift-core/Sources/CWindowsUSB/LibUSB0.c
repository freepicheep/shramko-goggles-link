// The libusb-win32 family of drivers. Ported from _libusb0_backend and _libusb0_links in orchestrator/goggles_usb.py; DJI's form
// of the device list follows Ammaar-Alam/goggles-bridge usb_transport.py (GPL-3.0).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#include "CWindowsUSB.h"
#include <stddef.h>
#include <string.h>

// As in libusb-win32's lusb0_usb.h, which packs everything.
#pragma pack(push, 1)
typedef struct { uint8_t length, type, address, attributes; uint16_t packet; uint8_t interval, refresh, synch; void *extra; int extra_length; } endpoint_t;
typedef struct {
    uint8_t length, type, number, alternate, endpoint_count, class, subclass, protocol, name;
    const endpoint_t *endpoints;
    void *extra;
    int extra_length;
} setting_t;
typedef struct { const setting_t *settings; int count; } interface_t;
typedef struct {
    uint8_t length, type;
    uint16_t total;
    uint8_t interface_count, value, name, attributes, power;
    const interface_t *interfaces;
    void *extra;
    int extra_length;
} config_t;
typedef struct {
    uint8_t length, type;
    uint16_t usb;
    uint8_t class, subclass, protocol, packet;
    uint16_t vendor, product, release;
    uint8_t manufacturer, product_index, serial, config_count;
} descriptor_t;
typedef struct { void *next, *previous; char name[512]; void *devices; uint32_t location; void *root; } bus_t;
/// What follows the names of a device.
typedef struct { const void *bus; descriptor_t descriptor; const config_t *config; } device_t;
#pragma pack(pop)

enum { NAME = 512, VENDOR = 0x2CA3, PRODUCT = 0x0020 };

/// The stock library has one name of 512 characters in a device, DJI's has two. The pointer back to the bus tells which.
static const device_t *after_names(const char *device, const void *bus) {
    for (int names = 1; names <= 2; names++) {
        const device_t *found = (const device_t *)(device + 2 * sizeof(void *) + (size_t)names * NAME);
        if (found->bus == bus) return found;
    }
    return NULL;
}

int32_t sgl_libusb0_nodes(const sgl_libusb0 *library, sgl_libusb0_node *nodes, int32_t most) {
    if (library->find_busses() < 0 || library->find_devices() < 0) return 0;
    int32_t count = 0;
    for (const bus_t *bus = library->get_busses(); bus != NULL; bus = bus->next) {
        for (char *device = bus->devices; device != NULL; device = *(char **)device) {
            const device_t *about = after_names(device, bus);
            if (about == NULL) return -1;
            if (about->descriptor.vendor != VENDOR || about->descriptor.product != PRODUCT || about->config == NULL) continue;
            for (int i = 0; i < about->config->interface_count && about->config->interfaces != NULL && count < most; i++) {
                const interface_t *interface = &about->config->interfaces[i];
                if (interface->settings == NULL || interface->count < 1) continue;
                const setting_t *setting = &interface->settings[0];
                sgl_libusb0_node *node = &nodes[count++];
                memset(node, 0, sizeof(*node));
                node->device = device;
                node->interface = setting->number;
                node->product_index = about->descriptor.product_index;
                for (int e = 0; setting->endpoints != NULL && e < setting->endpoint_count && e < 8; e++)
                    node->endpoints[e] = setting->endpoints[e].address;
            }
        }
    }
    return count;
}

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

bool sgl_libusb0_load(const uint16_t *name, sgl_libusb0 *library) {
    HMODULE module = LoadLibraryExW((LPCWSTR)name, NULL, LOAD_LIBRARY_SEARCH_SYSTEM32);
    if (module == NULL) return false;
    static const char *const names[] = {
        "usb_init", "usb_find_busses", "usb_find_devices", "usb_get_busses", "usb_open", "usb_close", "usb_claim_interface",
        "usb_release_interface", "usb_control_msg", "usb_bulk_write", "usb_bulk_read", "usb_strerror",
    };
    FARPROC found[sizeof(names) / sizeof(names[0])];
    _Static_assert(sizeof(found) == sizeof(sgl_libusb0), "one name for each function, in the order of the table");
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        found[i] = GetProcAddress(module, names[i]);
        if (found[i] == NULL) return false;
    }
    memcpy(library, found, sizeof(found));
    library->init();
    return true;        // stays loaded: the next look uses it again
}
#endif
