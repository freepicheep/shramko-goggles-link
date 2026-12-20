// Linux libusb-1.0 wrapper loaded dynamically via dlopen("libusb-1.0.so.0") so no libusb-1.0-dev
// headers are needed at compile time. Empty stubs on non-Linux platforms.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#ifndef C_LINUX_USB_H
#define C_LINUX_USB_H
#include <stdbool.h>
#include <stdint.h>

#define SGL_LINUX_MAX_IFACES 16
#define SGL_LINUX_MAX_EPS 8

typedef struct {
    int32_t number;
    uint8_t iface_class;
    uint8_t iface_subclass;
    uint8_t iface_protocol;
    uint8_t endpoint_count;
    uint8_t endpoints[SGL_LINUX_MAX_EPS];
} sgl_linux_iface;

typedef struct {
    uint8_t bus;
    uint8_t address;
    uint16_t bcd_device;
    char product_name[128];
    char location[64];
    int32_t interface_count;
    sgl_linux_iface interfaces[SGL_LINUX_MAX_IFACES];
} sgl_linux_dev;

typedef struct sgl_linux_link sgl_linux_link;

/// Lists matching USB devices without sending any vendor packet to the device.
/// Returns count (>= 0) or negative error (-99 = libusb-1.0.so.0 not installed).
int32_t sgl_linux_usb_list(uint16_t vid, uint16_t pid, sgl_linux_dev *out, int32_t max_count);

/// Opens one specific device by bus + address and claims `interface_number`.
/// Returns 0 on success or negative libusb error code (-3=access, -4=no device, -6=busy, -99=no libusb).
int32_t sgl_linux_usb_open(
    uint8_t bus,
    uint8_t address,
    int32_t interface_number,
    uint8_t ep_out,
    uint8_t ep_in,
    sgl_linux_link **out
);

int32_t sgl_linux_usb_write(sgl_linux_link *link, const uint8_t *data, int32_t length, uint32_t timeout_ms);
int32_t sgl_linux_usb_read(sgl_linux_link *link, uint8_t *buffer, int32_t *length, uint32_t timeout_ms);
void sgl_linux_usb_close(sgl_linux_link *link);

#endif
