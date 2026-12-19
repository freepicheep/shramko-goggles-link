// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#include "CFakeLibUSB0.h"
#include <string.h>

// Written byte by byte at the places PyUSB's libusb0 backend has for 64-bit Windows, so that a wrong structure in LibUSB0.c shows.
static char bus[600], devices[2][1200], configs[2][40], interfaces[2][12], settings[2][29], endpoints[2][42];
static fake_form form;
static fake_strings strings;
static bool busy;
static int open_count, claimed, requests, answer_count, written_count, written_endpoint;
static char answer[256], written[256];

static void pointer(char *place, const void *to) { memcpy(place, &to, sizeof(to)); }

static void build(void) {
    memset(bus, 0, sizeof(bus));
    pointer(bus + 528, devices[0]);
    for (int i = 0; i < 2; i++) {
        const int number = 3 + i, names = form == FAKE_STOCK ? 512 : form == FAKE_DJI ? 1024 : 256;
        char *device = devices[i], *rest = device + 16 + names;
        memset(device, 0, sizeof(devices[i]));
        pointer(device, i == 0 ? devices[1] : NULL);
        pointer(rest, bus);
        char *descriptor = rest + 8;
        const unsigned char ids[4] = { 0xA3, 0x2C, 0x20, 0x00 };
        memcpy(descriptor + 8, ids, 4);
        descriptor[15] = (char)(8 + number);        // the name of the interface, not of the product
        pointer(descriptor + 18, configs[i]);
        configs[i][4] = 1;
        pointer(configs[i] + 9, interfaces[i]);
        pointer(interfaces[i], settings[i]);
        interfaces[i][8] = 1;
        settings[i][2] = (char)number;
        settings[i][4] = 2;
        pointer(settings[i] + 9, endpoints[i]);
        endpoints[i][2] = (char)number;
        endpoints[i][21 + 2] = (char)(0x80 | (number + 1));
    }
}

static void init(void) {}
static int find(void) { return 1; }
static void *get_busses(void) { return bus; }
static void *open_device(void *device) { open_count++; return device; }
static int close_device(void *handle) { (void)handle; open_count--; return 0; }
static int claim(void *handle, int interface) {
    (void)handle;
    if (busy) return -22;
    claimed = interface;
    return 0;
}
static int release(void *handle, int interface) { (void)handle; (void)interface; claimed = -1; return 0; }
static char *last_error(void) { return busy ? "could not claim interface, device is BUSY" : "gone"; }

static int control(void *handle, int type, int request, int value, int index, char *bytes, int size, int milliseconds) {
    (void)handle; (void)size; (void)milliseconds;
    requests++;
    if (type != 0x80 || request != 6 || strings == FAKE_SILENT) return -116;
    if (strings == FAKE_NO_STRINGS) return -22;
    const int number = value & 0xFF;
    if (number == 0) {
        memcpy(bytes, "\x04\x03\x09\x04", 4);
        return 4;
    }
    if (index != 0x0409) return -22;
    const char *text = number == 1 ? "DJI" : number == 2 ? (strings == FAKE_NAMED ? "Goggles3-X" : "GogglesIntegra-X")
        : number >= 11 && number <= 15 ? "BULK Interface" : NULL;
    if (text == NULL) return -22;
    const int length = (int)strlen(text);
    bytes[0] = (char)(2 + 2 * length);
    bytes[1] = 3;
    for (int i = 0; i < length; i++) {
        bytes[2 + 2 * i] = text[i];
        bytes[3 + 2 * i] = 0;
    }
    return 2 + 2 * length;
}

static int write_bulk(void *handle, int endpoint, const char *bytes, int size, int milliseconds) {
    (void)handle; (void)milliseconds;
    if (answer_count < 0) return answer_count;
    written_endpoint = endpoint;
    written_count = size;
    memcpy(written, bytes, (size_t)size);
    return size;
}

static int read_bulk(void *handle, int endpoint, char *bytes, int size, int milliseconds) {
    (void)handle; (void)size; (void)milliseconds;
    if (endpoint != 0x85) return -22;
    if (answer_count > 0) memcpy(bytes, answer, (size_t)answer_count);
    return answer_count;
}

sgl_libusb0 fake_library(fake_form new_form, fake_strings new_strings, bool is_busy) {
    form = new_form;
    strings = new_strings;
    busy = is_busy;
    open_count = requests = answer_count = written_count = 0;
    claimed = -1;
    build();
    return (sgl_libusb0){ init, find, find, get_busses, open_device, close_device, claim, release, control, write_bulk, read_bulk, last_error };
}

void fake_answer(const char *bytes, int count) {
    answer_count = count;
    if (count > 0) memcpy(answer, bytes, (size_t)count);
}
int fake_open_count(void) { return open_count; }
int fake_claimed_interface(void) { return claimed; }
int fake_requests(void) { return requests; }
int fake_last_write(char *bytes, int size, int *endpoint) {
    memcpy(bytes, written, (size_t)(written_count < size ? written_count : size));
    *endpoint = written_endpoint;
    return written_count;
}
