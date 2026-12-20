// Dynamic libusb-1.0 loader and bulk link for Linux. Compiles as clean no-ops on macOS/Windows.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#include "CLinuxUSB.h"
#include <stddef.h>
#include <string.h>

#ifndef __linux__

int32_t sgl_linux_usb_list(uint16_t vid, uint16_t pid, sgl_linux_dev *out, int32_t max_count) {
    (void)vid; (void)pid; (void)out; (void)max_count;
    return 0;
}

int32_t sgl_linux_usb_open(uint8_t bus, uint8_t address, int32_t interface_number,
                           uint8_t ep_out, uint8_t ep_in, sgl_linux_link **out) {
    (void)bus; (void)address; (void)interface_number; (void)ep_out; (void)ep_in;
    if (out) *out = NULL;
    return -99;
}

int32_t sgl_linux_usb_write(sgl_linux_link *link, const uint8_t *data, int32_t length, uint32_t timeout_ms) {
    (void)link; (void)data; (void)length; (void)timeout_ms;
    return -99;
}

int32_t sgl_linux_usb_read(sgl_linux_link *link, uint8_t *buffer, int32_t *length, uint32_t timeout_ms) {
    (void)link; (void)buffer; (void)timeout_ms;
    if (length) *length = 0;
    return -99;
}

void sgl_linux_usb_close(sgl_linux_link *link) {
    (void)link;
}

#else

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>

// Minimal ABI-stable libusb-1.0 structs (matching libusb.h v1.0.x on Linux).
typedef struct libusb_context libusb_context;
typedef struct libusb_device libusb_device;
typedef struct libusb_device_handle libusb_device_handle;

struct sgl_libusb_device_descriptor {
    uint8_t bLength;
    uint8_t bDescriptorType;
    uint16_t bcdUSB;
    uint8_t bDeviceClass;
    uint8_t bDeviceSubClass;
    uint8_t bDeviceProtocol;
    uint8_t bMaxPacketSize0;
    uint16_t idVendor;
    uint16_t idProduct;
    uint16_t bcdDevice;
    uint8_t iManufacturer;
    uint8_t iProduct;
    uint8_t iSerialNumber;
    uint8_t bNumConfigurations;
};

struct sgl_libusb_endpoint_descriptor {
    uint8_t bLength;
    uint8_t bDescriptorType;
    uint8_t bEndpointAddress;
    uint8_t bmAttributes;
    uint16_t wMaxPacketSize;
    uint8_t bInterval;
    uint8_t bRefresh;
    uint8_t bSynchAddress;
    const unsigned char *extra;
    int extra_length;
};

struct sgl_libusb_interface_descriptor {
    uint8_t bLength;
    uint8_t bDescriptorType;
    uint8_t bInterfaceNumber;
    uint8_t bAlternateSetting;
    uint8_t bNumEndpoints;
    uint8_t bInterfaceClass;
    uint8_t bInterfaceSubClass;
    uint8_t bInterfaceProtocol;
    uint8_t iInterface;
    const struct sgl_libusb_endpoint_descriptor *endpoint;
    const unsigned char *extra;
    int extra_length;
};

struct sgl_libusb_interface {
    const struct sgl_libusb_interface_descriptor *altsetting;
    int num_altsetting;
};

struct sgl_libusb_config_descriptor {
    uint8_t bLength;
    uint8_t bDescriptorType;
    uint16_t wTotalLength;
    uint8_t bNumInterfaces;
    uint8_t bConfigurationValue;
    uint8_t iConfiguration;
    uint8_t bmAttributes;
    uint8_t MaxPower;
    const struct sgl_libusb_interface *interface;
    const unsigned char *extra;
    int extra_length;
};

typedef struct {
    void *dl;
    int (*init)(libusb_context **);
    void (*exit)(libusb_context *);
    ssize_t (*get_device_list)(libusb_context *, libusb_device ***);
    void (*free_device_list)(libusb_device **, int);
    uint8_t (*get_bus_number)(libusb_device *);
    uint8_t (*get_device_address)(libusb_device *);
    int (*get_port_numbers)(libusb_device *, uint8_t *, int);
    int (*get_device_descriptor)(libusb_device *, struct sgl_libusb_device_descriptor *);
    int (*get_active_config_descriptor)(libusb_device *, struct sgl_libusb_config_descriptor **);
    void (*free_config_descriptor)(struct sgl_libusb_config_descriptor *);
    int (*open)(libusb_device *, libusb_device_handle **);
    void (*close)(libusb_device_handle *);
    int (*get_string_descriptor_ascii)(libusb_device_handle *, uint8_t, unsigned char *, int);
    int (*set_auto_detach_kernel_driver)(libusb_device_handle *, int);
    int (*claim_interface)(libusb_device_handle *, int);
    int (*release_interface)(libusb_device_handle *, int);
    int (*bulk_transfer)(libusb_device_handle *, unsigned char, unsigned char *, int, int *, unsigned int);
} libusb_api;

static libusb_api g_api;
static bool g_api_tried = false;
static bool g_api_ok = false;

static bool load_libusb(void) {
    if (g_api_tried) return g_api_ok;
    g_api_tried = true;
    void *dl = dlopen("libusb-1.0.so.0", RTLD_LAZY);
    if (!dl) dl = dlopen("libusb-1.0.so", RTLD_LAZY);
    if (!dl) return false;

#define LOAD_SYM(field, name) do { \
    *(void **)(&g_api.field) = dlsym(dl, name); \
    if (!g_api.field) { dlclose(dl); return false; } \
} while (0)

    g_api.dl = dl;
    LOAD_SYM(init, "libusb_init");
    LOAD_SYM(exit, "libusb_exit");
    LOAD_SYM(get_device_list, "libusb_get_device_list");
    LOAD_SYM(free_device_list, "libusb_free_device_list");
    LOAD_SYM(get_bus_number, "libusb_get_bus_number");
    LOAD_SYM(get_device_address, "libusb_get_device_address");
    LOAD_SYM(get_port_numbers, "libusb_get_port_numbers");
    LOAD_SYM(get_device_descriptor, "libusb_get_device_descriptor");
    LOAD_SYM(get_active_config_descriptor, "libusb_get_active_config_descriptor");
    LOAD_SYM(free_config_descriptor, "libusb_free_config_descriptor");
    LOAD_SYM(open, "libusb_open");
    LOAD_SYM(close, "libusb_close");
    LOAD_SYM(get_string_descriptor_ascii, "libusb_get_string_descriptor_ascii");
    LOAD_SYM(set_auto_detach_kernel_driver, "libusb_set_auto_detach_kernel_driver");
    LOAD_SYM(claim_interface, "libusb_claim_interface");
    LOAD_SYM(release_interface, "libusb_release_interface");
    LOAD_SYM(bulk_transfer, "libusb_bulk_transfer");
#undef LOAD_SYM

    g_api_ok = true;
    return true;
}

static void read_sysfs_product(uint8_t bus, const uint8_t *ports, int port_count, char *out, size_t out_len) {
    out[0] = '\0';
    if (port_count <= 0) return;
    char path[256];
    int pos = snprintf(path, sizeof(path), "/sys/bus/usb/devices/%u-", (unsigned)bus);
    for (int i = 0; i < port_count && pos < (int)sizeof(path) - 16; i++) {
        pos += snprintf(path + pos, sizeof(path) - (size_t)pos, "%s%u", i == 0 ? "" : ".", (unsigned)ports[i]);
    }
    snprintf(path + pos, sizeof(path) - (size_t)pos, "/product");
    FILE *f = fopen(path, "r");
    if (!f) return;
    if (fgets(out, (int)out_len, f)) {
        size_t len = strlen(out);
        while (len > 0 && (out[len - 1] == '\n' || out[len - 1] == '\r')) {
            out[--len] = '\0';
        }
    }
    fclose(f);
}

int32_t sgl_linux_usb_list(uint16_t vid, uint16_t pid, sgl_linux_dev *out, int32_t max_count) {
    if (!load_libusb()) return -99;
    libusb_context *ctx = NULL;
    if (g_api.init(&ctx) != 0) return -99;

    libusb_device **list = NULL;
    ssize_t n = g_api.get_device_list(ctx, &list);
    int32_t found = 0;

    for (ssize_t i = 0; i < n && found < max_count; i++) {
        struct sgl_libusb_device_descriptor desc;
        if (g_api.get_device_descriptor(list[i], &desc) != 0) continue;
        if (desc.idVendor != vid || desc.idProduct != pid) continue;

        sgl_linux_dev item;
        memset(&item, 0, sizeof(item));
        item.bus = g_api.get_bus_number(list[i]);
        item.address = g_api.get_device_address(list[i]);
        item.bcd_device = desc.bcdDevice;
        snprintf(item.location, sizeof(item.location), "bus-%u-addr-%u", (unsigned)item.bus, (unsigned)item.address);

        uint8_t ports[8];
        int pcount = g_api.get_port_numbers(list[i], ports, 8);
        read_sysfs_product(item.bus, ports, pcount, item.product_name, sizeof(item.product_name));
        if (item.product_name[0] == '\0' && desc.iProduct != 0) {
            libusb_device_handle *h = NULL;
            if (g_api.open(list[i], &h) == 0 && h != NULL) {
                int slen = g_api.get_string_descriptor_ascii(
                    h, desc.iProduct, (unsigned char *)item.product_name, (int)sizeof(item.product_name) - 1
                );
                if (slen > 0) item.product_name[slen] = '\0';
                g_api.close(h);
            }
        }

        struct sgl_libusb_config_descriptor *cfg = NULL;
        if (g_api.get_active_config_descriptor(list[i], &cfg) == 0 && cfg != NULL) {
            for (int k = 0; k < cfg->bNumInterfaces && item.interface_count < SGL_LINUX_MAX_IFACES; k++) {
                const struct sgl_libusb_interface *intf = &cfg->interface[k];
                if (intf->num_altsetting <= 0) continue;
                const struct sgl_libusb_interface_descriptor *alt = &intf->altsetting[0];
                sgl_linux_iface *dst = &item.interfaces[item.interface_count++];
                dst->number = alt->bInterfaceNumber;
                dst->iface_class = alt->bInterfaceClass;
                dst->iface_subclass = alt->bInterfaceSubClass;
                dst->iface_protocol = alt->bInterfaceProtocol;
                dst->endpoint_count = 0;
                for (int e = 0; e < alt->bNumEndpoints && dst->endpoint_count < SGL_LINUX_MAX_EPS; e++) {
                    dst->endpoints[dst->endpoint_count++] = alt->endpoint[e].bEndpointAddress;
                }
            }
            g_api.free_config_descriptor(cfg);
        }
        out[found++] = item;
    }

    if (list) g_api.free_device_list(list, 1);
    g_api.exit(ctx);
    return found;
}

struct sgl_linux_link {
    libusb_context *ctx;
    libusb_device_handle *handle;
    int32_t interface_number;
    uint8_t ep_out;
    uint8_t ep_in;
};

int32_t sgl_linux_usb_open(
    uint8_t bus,
    uint8_t address,
    int32_t interface_number,
    uint8_t ep_out,
    uint8_t ep_in,
    sgl_linux_link **out
) {
    if (out) *out = NULL;
    if (!load_libusb()) return -99;
    libusb_context *ctx = NULL;
    int rc = g_api.init(&ctx);
    if (rc != 0) return rc;

    libusb_device **list = NULL;
    ssize_t n = g_api.get_device_list(ctx, &list);
    libusb_device_handle *handle = NULL;
    int open_rc = -4; // LIBUSB_ERROR_NO_DEVICE

    for (ssize_t i = 0; i < n; i++) {
        if (g_api.get_bus_number(list[i]) == bus && g_api.get_device_address(list[i]) == address) {
            open_rc = g_api.open(list[i], &handle);
            break;
        }
    }
    if (list) g_api.free_device_list(list, 1);
    if (open_rc != 0 || handle == NULL) {
        g_api.exit(ctx);
        return open_rc;
    }

    (void)g_api.set_auto_detach_kernel_driver(handle, 1);
    int claim_rc = g_api.claim_interface(handle, interface_number);
    if (claim_rc != 0) {
        g_api.close(handle);
        g_api.exit(ctx);
        return claim_rc;
    }

    sgl_linux_link *link = (sgl_linux_link *)calloc(1, sizeof(sgl_linux_link));
    if (!link) {
        g_api.release_interface(handle, interface_number);
        g_api.close(handle);
        g_api.exit(ctx);
        return -11;
    }
    link->ctx = ctx;
    link->handle = handle;
    link->interface_number = interface_number;
    link->ep_out = ep_out;
    link->ep_in = ep_in;
    *out = link;
    return 0;
}

int32_t sgl_linux_usb_write(sgl_linux_link *link, const uint8_t *data, int32_t length, uint32_t timeout_ms) {
    if (!link || !link->handle) return -4;
    int transferred = 0;
    return g_api.bulk_transfer(link->handle, link->ep_out, (unsigned char *)data, length, &transferred, timeout_ms);
}

int32_t sgl_linux_usb_read(sgl_linux_link *link, uint8_t *buffer, int32_t *length, uint32_t timeout_ms) {
    if (!link || !link->handle || !length) return -4;
    int transferred = 0;
    int rc = g_api.bulk_transfer(link->handle, link->ep_in, buffer, *length, &transferred, timeout_ms);
    *length = transferred;
    return rc;
}

void sgl_linux_usb_close(sgl_linux_link *link) {
    if (!link) return;
    if (link->handle) {
        g_api.release_interface(link->handle, link->interface_number);
        g_api.close(link->handle);
    }
    if (link->ctx) g_api.exit(link->ctx);
    free(link);
}

#endif
