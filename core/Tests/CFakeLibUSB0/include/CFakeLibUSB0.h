// A library of the libusb-win32 family with one device, as a test describes it. Part of Shramko Goggles Link (AGPL-3.0-or-later).
#ifndef C_FAKE_LIBUSB0_H
#define C_FAKE_LIBUSB0_H
#include "CWindowsUSB.h"

typedef enum { FAKE_STOCK, FAKE_DJI, FAKE_UNKNOWN } fake_form;
typedef enum { FAKE_NAMED, FAKE_OTHER_NAME, FAKE_NO_STRINGS, FAKE_SILENT } fake_strings;

/// The functions of the library, with two nodes of one device: interface 3 and interface 4. Nothing is open after this.
sgl_libusb0 fake_library(fake_form form, fake_strings strings, bool is_busy);
/// What the goggles send next. A negative count is an error code.
void fake_answer(const char *bytes, int count);
int fake_open_count(void);
int fake_claimed_interface(void);       // -1: none
int fake_last_write(char *bytes, int size, int *endpoint);
int fake_requests(void);                // string requests since fake_library
#endif
