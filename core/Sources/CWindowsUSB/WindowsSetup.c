// Which programs run, and the one step with administrator rights: Windows' own WinUSB driver on an interface of the goggles.
// Ported from orchestrator/winpnp.py (_snapshot, _process_path, bind_winusb, run_elevated) and restore_usb in
// shramko_goggles_link.py.
// Part of Shramko Goggles Link (AGPL-3.0-or-later).
#include "CWindowsUSB.h"

#ifdef _WIN32
#define UNICODE
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <setupapi.h>
#include <cfgmgr32.h>
#include <newdev.h>
#include <shellapi.h>
#include <shlobj.h>
#include <tlhelp32.h>

bool sgl_programs(uint16_t *names, uint32_t length, uint32_t *numbers, uint32_t most) {
    HANDLE list = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (list == INVALID_HANDLE_VALUE) return false;
    PROCESSENTRY32W program = { .dwSize = sizeof(program) };
    uint32_t used = 0, count = 0;
    bool more = Process32FirstW(list, &program), fits = true;
    if (!more) fits = false;                // a list without one program is not true: this one runs
    while (more && fits) {
        uint32_t size = (uint32_t)lstrlenW(program.szExeFile) + 1;
        fits = count < most && used + size + 1 <= length;
        if (fits && size > 1) {
            CopyMemory(names + used, program.szExeFile, size * sizeof(WCHAR));
            numbers[count++] = program.th32ProcessID;
            used += size;
        }
        if (fits) more = Process32NextW(list, &program);
    }
    // Any other end cuts the list short.
    bool whole = fits && GetLastError() == ERROR_NO_MORE_FILES;
    CloseHandle(list);
    if (whole) names[used] = 0;
    return whole;
}

bool sgl_program_path(uint32_t number, uint16_t *path, uint32_t length) {
    HANDLE program = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, number);
    if (program == NULL) return false;
    DWORD size = length;
    bool ok = QueryFullProcessImageNameW(program, 0, (LPWSTR)path, &size);
    CloseHandle(program);
    return ok;
}

void sgl_wait(uint32_t milliseconds) { Sleep(milliseconds); }

bool sgl_is_administrator(void) { return IsUserAnAdmin(); }

uint32_t sgl_run_as_administrator(const uint16_t *program, const uint16_t *arguments, uint32_t milliseconds, uint32_t *exit_code) {
    SHELLEXECUTEINFOW start = {
        .cbSize = sizeof(start), .fMask = SEE_MASK_NOCLOSEPROCESS, .lpVerb = L"runas",
        .lpFile = (LPCWSTR)program, .lpParameters = (LPCWSTR)arguments, .nShow = SW_HIDE,
    };
    if (!ShellExecuteExW(&start)) return GetLastError();
    if (start.hProcess == NULL) return ERROR_INVALID_HANDLE;
    DWORD waited = WaitForSingleObject(start.hProcess, milliseconds), code = 1;
    if (waited == WAIT_OBJECT_0) GetExitCodeProcess(start.hProcess, &code);
    CloseHandle(start.hProcess);
    *exit_code = code;
    return waited;
}

// MARK: The driver

/// How sure it is that a driver of winusb.inf is the wanted one: 2 = its section and its hardware id say so, 1 = one of them.
/// Its description is in the user's language (#7).
static int match(HDEVINFO devices, SP_DEVINFO_DATA *device, SP_DRVINFO_DATA_W *driver, bool adb) {
    union { SP_DRVINFO_DETAIL_DATA_W detail; BYTE room[8192]; } about;
    ZeroMemory(&about, sizeof(about));
    about.detail.cbSize = sizeof(SP_DRVINFO_DETAIL_DATA_W);
    if (!SetupDiGetDriverInfoDetailW(devices, device, driver, &about.detail, sizeof(about), NULL)) return 0;
    return (lstrcmpiW(about.detail.SectionName, adb ? L"ADB" : L"WINUSB") == 0)
        + (lstrcmpiW(about.detail.HardwareID, adb ? L"USB\\Class_ff&SubClass_42&Prot_01" : L"USB\\MS_COMP_WINUSB") == 0);
}

static DWORD install(HDEVINFO devices, const uint16_t *node, bool adb) {
    SP_DEVINFO_DATA device = { .cbSize = sizeof(device) };
    if (!SetupDiOpenDeviceInfoW(devices, (PCWSTR)node, NULL, 0, &device)) return GetLastError();

    // What "Let me pick" in the Device Manager does: the node gets the class of winusb.inf first.
    static const WCHAR class[] = L"{88BAE032-5A81-49F0-BC3D-A4FF138216D6}";
    SetupDiSetDeviceRegistryPropertyW(devices, &device, SPDRP_CLASSGUID, (const BYTE *)class, sizeof(class));
    SP_DEVINFO_DATA again = { .cbSize = sizeof(again) };
    if (SetupDiEnumDeviceInfo(devices, 0, &again)) device = again;

    SP_DEVINSTALL_PARAMS_W options = { .cbSize = sizeof(options) };
    if (!SetupDiGetDeviceInstallParamsW(devices, &device, &options)) return GetLastError();
    options.Flags |= DI_ENUMSINGLEINF;
    options.FlagsEx |= DI_FLAGSEX_ALLOWEXCLUDEDDRVS;
    UINT size = GetSystemWindowsDirectoryW(options.DriverPath, MAX_PATH);
    static const WCHAR inf[] = L"\\INF\\winusb.inf";
    if (size == 0 || size + sizeof(inf) / sizeof(WCHAR) > MAX_PATH) return ERROR_PATH_NOT_FOUND;
    lstrcatW(options.DriverPath, inf);
    if (!SetupDiSetDeviceInstallParamsW(devices, &device, &options)
        || !SetupDiBuildDriverInfoList(devices, &device, SPDIT_CLASSDRIVER)) return GetLastError();

    SP_DRVINFO_DATA_W driver = { .cbSize = sizeof(driver) }, one = driver;
    int best = 0;
    for (DWORD i = 0; SetupDiEnumDriverInfoW(devices, &device, SPDIT_CLASSDRIVER, i, &one); i++, one.cbSize = sizeof(one)) {
        int how = match(devices, &device, &one, adb);
        if (how > best) {
            best = how;
            driver = one;
        }
    }
    if (best == 0) return ERROR_NOT_FOUND;
    BOOL needs_restart = FALSE;
    if (!SetupDiSetSelectedDriverW(devices, &device, &driver)
        || !DiInstallDevice(NULL, devices, &device, &driver, 0, &needs_restart)) return GetLastError();
    if (adb) return ERROR_SUCCESS;          // its section names the interface itself

    // Under this class a program finds the interface. Two zeros end the list.
    static const WCHAR name[] = L"{5C1B7A0E-3B6D-4E0A-9C55-6A7B0D2E9F31}\0";
    HKEY key = SetupDiOpenDevRegKey(devices, &device, DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_SET_VALUE | KEY_QUERY_VALUE);
    if (key == INVALID_HANDLE_VALUE) return GetLastError();
    LSTATUS status = RegSetValueExW(key, L"DeviceInterfaceGUIDs", 0, REG_MULTI_SZ, (const BYTE *)name, sizeof(name));
    RegCloseKey(key);
    if (status != ERROR_SUCCESS) return (DWORD)status;
    // The driver names its interfaces when it starts.
    CONFIGRET off = CM_Disable_DevNode(device.DevInst, 0);
    Sleep(500);
    CONFIGRET on = CM_Enable_DevNode(device.DevInst, 0);
    return off == CR_SUCCESS && on == CR_SUCCESS ? ERROR_SUCCESS : ERROR_SUCCESS_REBOOT_REQUIRED;
}

uint32_t sgl_install_winusb(const uint16_t *node, bool adb) {
    HDEVINFO devices = SetupDiCreateDeviceInfoList(NULL, NULL);
    if (devices == INVALID_HANDLE_VALUE) return GetLastError();
    DWORD error = install(devices, node, adb);
    SetupDiDestroyDeviceInfoList(devices);
    return error;
}

// What `pnputil /remove-device` and `pnputil /scan-devices` do.
uint32_t sgl_remove_node(const uint16_t *node) {
    HDEVINFO devices = SetupDiCreateDeviceInfoList(NULL, NULL);
    if (devices == INVALID_HANDLE_VALUE) return GetLastError();
    SP_DEVINFO_DATA device = { .cbSize = sizeof(device) };
    DWORD error = ERROR_SUCCESS;
    BOOL needs_restart = FALSE;
    if (!SetupDiOpenDeviceInfoW(devices, (PCWSTR)node, NULL, 0, &device)
        || !DiUninstallDevice(NULL, devices, &device, 0, &needs_restart)) error = GetLastError();
    SetupDiDestroyDeviceInfoList(devices);
    return error;
}

uint32_t sgl_look_for_devices(void) {
    DEVINST root;
    CONFIGRET result = CM_Locate_DevNodeW(&root, NULL, CM_LOCATE_DEVNODE_NORMAL);
    if (result == CR_SUCCESS) result = CM_Reenumerate_DevNode(root, CM_REENUMERATE_NORMAL);
    return CM_MapCrToWin32Err(result, ERROR_GEN_FAILURE);
}
#endif
