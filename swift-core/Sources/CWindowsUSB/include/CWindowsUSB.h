// Windows' device list and WinUSB, as plain C for Swift (its WinSDK module has no SetupAPI and no cfgmgr32).
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
//
// Texts are UTF-16, as Windows has them. A list is its texts one after the other, each ended by a 0, and one more 0.
#ifndef C_WINDOWS_USB_H
#define C_WINDOWS_USB_H
#include <stdbool.h>
#include <stdint.h>

typedef enum {
    SGL_BUS_NAME,           // what the device calls itself ("Goggles3-<serial>")
    SGL_LOCATION,           // "Port_#0003.Hub_#0002"
    SGL_SERVICE,            // the driver: "WinUSB", "libusb0", nothing
    SGL_PARENT,             // id of the node above
    SGL_HARDWARE_IDS,       // list
    SGL_COMPATIBLE_IDS,     // list
} sgl_property;

// All of this only reads what Windows knows. Nothing is opened, nothing is sent.

/// Ids of the USB device nodes that are connected now, as a list. False when Windows did not say.
bool sgl_usb_nodes(uint16_t *list, uint32_t length);
/// False, and an empty text or list, when the node has no such property.
bool sgl_node_property(const uint16_t *node, sgl_property property, uint16_t *text, uint32_t length);
/// The Device Manager's problem code: 0 = works, 28 = no driver, -1 = the node is gone.
int32_t sgl_node_problem(const uint16_t *node);
/// The path under which a WinUSB node can be opened.
bool sgl_node_path(const uint16_t *node, uint16_t *path, uint32_t length);

// One pair of bulk endpoints, held for this program. Every call gives 0 or the Windows error code.

typedef struct sgl_link sgl_link;
uint32_t sgl_link_open(const uint16_t *path, uint8_t out, uint8_t in, sgl_link **link);
void sgl_link_close(sgl_link *link);
uint32_t sgl_link_write(sgl_link *link, const uint8_t *bytes, uint32_t count, uint32_t milliseconds);
/// `count` is how many bytes fit; then how many came, also with an error.
uint32_t sgl_link_read(sgl_link *link, uint8_t *bytes, uint32_t *count, uint32_t milliseconds);

#endif
