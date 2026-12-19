// Ported from orchestrator/winpnp.py (usb_nodes, interface_guids, interface_path) and WinUsbLink in
// orchestrator/goggles_usb.py. Part of Shramko Goggles Link (AGPL-3.0-or-later).
#include "CWindowsUSB.h"

#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <initguid.h>
#include <devpropdef.h>
#include <devpkey.h>
#include <cfgmgr32.h>
#include <objbase.h>
#include <stdlib.h>
#include <winusb.h>

_Static_assert(sizeof(WCHAR) == sizeof(uint16_t), "texts are UTF-16");

static bool locate(const uint16_t *node, DEVINST *found) {
    return CM_Locate_DevNodeW(found, (DEVINSTID_W)node, CM_LOCATE_DEVNODE_NORMAL) == CR_SUCCESS;
}

bool sgl_usb_nodes(uint16_t *list, uint32_t length) {
    return CM_Get_Device_ID_ListW(L"USB", (PZZWSTR)list, length,
                                  CM_GETIDLIST_FILTER_ENUMERATOR | CM_GETIDLIST_FILTER_PRESENT) == CR_SUCCESS;
}

bool sgl_node_property(const uint16_t *node, sgl_property property, uint16_t *text, uint32_t length) {
    if (length < 2) return false;
    text[0] = text[1] = 0;
    const DEVPROPKEY *key = NULL;
    switch (property) {
    case SGL_BUS_NAME: key = &DEVPKEY_Device_BusReportedDeviceDesc; break;
    case SGL_LOCATION: key = &DEVPKEY_Device_LocationInfo; break;
    case SGL_SERVICE: key = &DEVPKEY_Device_Service; break;
    case SGL_PARENT: key = &DEVPKEY_Device_Parent; break;
    case SGL_HARDWARE_IDS: key = &DEVPKEY_Device_HardwareIds; break;
    case SGL_COMPATIBLE_IDS: key = &DEVPKEY_Device_CompatibleIds; break;
    }
    DEVINST device;
    if (key == NULL || !locate(node, &device)) return false;
    DEVPROPTYPE type = 0;
    ULONG bytes = (length - 2) * sizeof(WCHAR);
    if (CM_Get_DevNode_PropertyW(device, key, &type, (PBYTE)text, &bytes, 0) != CR_SUCCESS
        || (type != DEVPROP_TYPE_STRING && type != DEVPROP_TYPE_STRING_LIST)) {
        text[0] = text[1] = 0;
        return false;
    }
    text[bytes / sizeof(WCHAR)] = text[bytes / sizeof(WCHAR) + 1] = 0;
    return true;
}

int32_t sgl_node_problem(const uint16_t *node) {
    DEVINST device;
    ULONG status = 0, problem = 0;
    if (!locate(node, &device) || CM_Get_DevNode_Status(&status, &problem, device, 0) != CR_SUCCESS) return -1;
    return (status & DN_HAS_PROBLEM) ? (int32_t)problem : 0;
}

/// The interface of this class that belongs to the node.
static bool path_of_class(const uint16_t *node, const WCHAR *text, uint16_t *path, uint32_t length) {
    GUID class;
    return CLSIDFromString(text, &class) == S_OK
        && CM_Get_Device_Interface_ListW(&class, (DEVINSTID_W)node, (PZZWSTR)path, length,
                                         CM_GET_DEVICE_INTERFACE_LIST_PRESENT) == CR_SUCCESS
        && path[0] != 0;
}

bool sgl_node_path(const uint16_t *node, uint16_t *path, uint32_t length) {
    // The classes are in the registry: what an INF, or this program's driver step, wrote for the node.
    static const WCHAR *const names[] = { L"DeviceInterfaceGUIDs", L"DeviceInterfaceGUID" };
    DEVINST device;
    HKEY key;
    if (length == 0) return false;
    path[0] = 0;
    if (!locate(node, &device)
        || CM_Open_DevNode_Key(device, KEY_QUERY_VALUE, 0, RegDisposition_OpenExisting, &key, CM_REGISTRY_HARDWARE) != CR_SUCCESS)
        return false;
    bool found = false;
    for (int i = 0; i < 2 && !found; i++) {
        WCHAR classes[512] = { 0 };
        DWORD bytes = sizeof(classes) - 2 * sizeof(WCHAR);
        if (RegGetValueW(key, NULL, names[i], RRF_RT_REG_SZ | RRF_RT_REG_MULTI_SZ, NULL, classes, &bytes) != ERROR_SUCCESS)
            continue;
        for (const WCHAR *one = classes; *one != 0 && !found; one += lstrlenW(one) + 1)
            found = path_of_class(node, one, path, length);
    }
    RegCloseKey(key);
    return found;
}

struct sgl_link {
    HANDLE file;
    WINUSB_INTERFACE_HANDLE usb;
    UCHAR out, in;
};

static bool has_pipe(WINUSB_INTERFACE_HANDLE usb, UCHAR endpoint) {
    WINUSB_PIPE_INFORMATION pipe;
    for (UCHAR i = 0; WinUsb_QueryPipe(usb, 0, i, &pipe); i++)
        if (pipe.PipeId == endpoint && pipe.PipeType == UsbdPipeTypeBulk) return true;
    return false;
}

uint32_t sgl_link_open(const uint16_t *path, uint8_t out, uint8_t in, sgl_link **link) {
    sgl_link *new = calloc(1, sizeof(*new));
    if (new == NULL) return ERROR_NOT_ENOUGH_MEMORY;
    new->out = out;
    new->in = in;
    new->file = CreateFileW((LPCWSTR)path, GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL,
                            OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OVERLAPPED, NULL);
    DWORD error = ERROR_SUCCESS;
    if (new->file == INVALID_HANDLE_VALUE || !WinUsb_Initialize(new->file, &new->usb)) {
        error = GetLastError();
    } else if (!has_pipe(new->usb, out) || !has_pipe(new->usb, in)) {
        error = ERROR_NOT_FOUND;
    }
    if (error != ERROR_SUCCESS) {
        sgl_link_close(new);
        return error;
    }
    *link = new;
    return ERROR_SUCCESS;
}

void sgl_link_close(sgl_link *link) {
    if (link->usb != NULL) WinUsb_Free(link->usb);
    if (link->file != INVALID_HANDLE_VALUE) CloseHandle(link->file);
    free(link);
}

static bool set_timeout(sgl_link *link, UCHAR endpoint, ULONG milliseconds) {
    return WinUsb_SetPipePolicy(link->usb, endpoint, PIPE_TRANSFER_TIMEOUT, sizeof(milliseconds), &milliseconds);
}

uint32_t sgl_link_write(sgl_link *link, const uint8_t *bytes, uint32_t count, uint32_t milliseconds) {
    ULONG sent = 0;
    if (!set_timeout(link, link->out, milliseconds)
        || !WinUsb_WritePipe(link->usb, link->out, (PUCHAR)bytes, count, &sent, NULL)) return GetLastError();
    return sent == count ? ERROR_SUCCESS : ERROR_SEM_TIMEOUT;
}

uint32_t sgl_link_read(sgl_link *link, uint8_t *bytes, uint32_t *count, uint32_t milliseconds) {
    ULONG came = 0;
    bool ok = set_timeout(link, link->in, milliseconds)
        && WinUsb_ReadPipe(link->usb, link->in, bytes, *count, &came, NULL);
    DWORD error = ok ? ERROR_SUCCESS : GetLastError();
    *count = came;
    return error;
}
#endif
