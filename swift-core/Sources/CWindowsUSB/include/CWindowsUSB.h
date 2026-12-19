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

// The driver that DJI Assistant 2 installs: libusb-win32, or DJI's own variants of it. Their functions are called through this
// table, so that the rest also runs on a computer without them.

typedef struct sgl_libusb0 {
    void (*init)(void);
    int (*find_busses)(void);
    int (*find_devices)(void);
    void *(*get_busses)(void);
    void *(*open)(void *device);
    int (*close)(void *handle);
    int (*claim)(void *handle, int interface);
    int (*release)(void *handle, int interface);
    int (*control)(void *handle, int type, int request, int value, int index, char *bytes, int size, int milliseconds);
    int (*write)(void *handle, int endpoint, const char *bytes, int size, int milliseconds);
    int (*read)(void *handle, int endpoint, char *bytes, int size, int milliseconds);
    char *(*last_error)(void);
} sgl_libusb0;

/// One interface of a node that such a driver lists. It names its nodes by a number, not as Windows does.
typedef struct {
    void *device;               // for `open`
    uint8_t interface, product_index;
    uint8_t endpoints[8];       // addresses, 0 = none
} sgl_libusb0_node;

/// "libusb0_device.dll", from Windows' own folder only. False when it is not there or lacks a function.
bool sgl_libusb0_load(const uint16_t *name, sgl_libusb0 *library);
/// The interfaces of every 2CA3:0020 node, at most `most`. -1 when the library's list is in a form this does not know.
int32_t sgl_libusb0_nodes(const sgl_libusb0 *library, sgl_libusb0_node *nodes, int32_t most);

// Programs that run on this PC.

/// The file names as a list, and their process numbers. False when Windows did not give the whole list.
bool sgl_programs(uint16_t *names, uint32_t length, uint32_t *numbers, uint32_t most);
void sgl_wait(uint32_t milliseconds);
/// The full path. False when Windows does not tell.
bool sgl_program_path(uint32_t number, uint16_t *path, uint32_t length);

// Putting Windows' own WinUSB driver on one interface, and the way back. These need administrator rights and give 0 or the
// Windows error code.

/// `adb`: as an Android interface instead of a plain WinUSB one. ERROR_SUCCESS_REBOOT_REQUIRED (3010): it is there, but works only
/// after the cable was pulled.
uint32_t sgl_install_winusb(const uint16_t *node, bool adb);
/// Takes the node out of Windows' device list. The next `sgl_look_for_devices` finds it again, and Windows then chooses its driver.
uint32_t sgl_remove_node(const uint16_t *node);
uint32_t sgl_look_for_devices(void);

bool sgl_is_administrator(void);
/// Starts a program with administrator rights: Windows asks the user. Waits until it ends, at most `milliseconds`.
/// WAIT_TIMEOUT (258) when it did not end in time.
uint32_t sgl_run_as_administrator(const uint16_t *program, const uint16_t *arguments, uint32_t milliseconds, uint32_t *exit_code);

#endif
