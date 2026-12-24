#define WIN32_LEAN_AND_MEAN

#include <windows.h>

#include <stdio.h>
#include <stdlib.h>
#include <wchar.h>
#include <wctype.h>

#ifndef WSL_DISTRIBUTION
#error WSL_DISTRIBUTION must be defined
#endif

#ifndef WSL_BINARY
#error WSL_BINARY must be defined
#endif

static const wchar_t mount_prefix[] = L"/mnt/";

static BOOL WINAPI ignore_ctrl_c(DWORD event)
{
    return event == CTRL_C_EVENT || event == CTRL_BREAK_EVENT;
}

static const wchar_t *translate_argument(const wchar_t *argument, wchar_t *buffer)
{
    const wchar_t *path = argument;
    if (*argument == L'-')
    {
        const wchar_t *equals = wcschr(argument, L'=');
        if (!equals)
        {
            return argument;
        }
        path = equals + 1;
    }

    if (!iswalpha(path[0]) || path[1] != L':' || (path[2] != L'\\' && path[2] != L'/'))
    {
        return argument;
    }

    wchar_t root[] = { (wchar_t)towupper(path[0]), L':', L'\\', L'\0' };
    if (GetDriveTypeW(root) == DRIVE_NO_ROOT_DIR)
    {
        return argument;
    }

    size_t option_length = (size_t)(path - argument);
    wmemcpy(buffer, argument, option_length);
    wchar_t *output = buffer + option_length;
    wcscpy(output, mount_prefix);
    output += ARRAYSIZE(mount_prefix) - 1;
    *output++ = (wchar_t)towlower(path[0]);
    for (path += 2; *path; path++)
    {
        *output++ = *path == L'\\' ? L'/' : *path;
    }
    *output = L'\0';
    return buffer;
}

static wchar_t *append_quoted_argument(wchar_t *output, const wchar_t *argument)
{
    if (*argument && !wcspbrk(argument, L" \t\""))
    {
        size_t length = wcslen(argument);
        wmemcpy(output, argument, length);
        return output + length;
    }

    *output++ = L'"';
    size_t backslashes = 0;
    for (; *argument; argument++)
    {
        // Double preceding backslashes before escaping a literal quote.
        if (*argument == L'"')
        {
            wmemset(output, L'\\', backslashes + 1);
            output += backslashes + 1;
        }
        *output++ = *argument;
        backslashes = *argument == L'\\' ? backslashes + 1 : 0;
    }

    // Double trailing backslashes before the closing quote, too.
    wmemset(output, L'\\', backslashes);
    output += backslashes;
    *output++ = L'"';
    return output;
}

static wchar_t *build_command_line(const wchar_t *wsl_path, int argc, wchar_t **argv)
{
    const wchar_t *prefix[] = { wsl_path, L"--distribution", WSL_DISTRIBUTION, L"--exec", WSL_BINARY };

    // Allow for doubled escapes, surrounding quotes, and a separator per argument.
    size_t capacity = 0;
    for (size_t i = 0; i < ARRAYSIZE(prefix); i++)
    {
        capacity += 2 * wcslen(prefix[i]) + 3;
    }

    size_t scratch_capacity = 0;
    for (int i = 1; i < argc; i++)
    {
        // A translated drive prefix like /mnt/c replaces the two characters C:.
        size_t length = wcslen(argv[i]) + ARRAYSIZE(mount_prefix) - 2;
        capacity += 2 * length + 3;
        if (length + 1 > scratch_capacity)
        {
            scratch_capacity = length + 1;
        }
    }

    // Reuse a single scratch buffer for arguments that need path translation.
    wchar_t *command_line = malloc((capacity + scratch_capacity) * sizeof(*command_line));
    if (!command_line)
    {
        return NULL;
    }

    wchar_t *scratch = command_line + capacity;
    wchar_t *output = command_line;
    for (size_t i = 0; i < ARRAYSIZE(prefix); i++)
    {
        output = append_quoted_argument(output, prefix[i]);
        *output++ = L' ';
    }
    for (int i = 1; i < argc; i++)
    {
        output = append_quoted_argument(output, translate_argument(argv[i], scratch));
        *output++ = L' ';
    }
    output[-1] = L'\0'; // Replace the final separator.
    return command_line;
}

int wmain(int argc, wchar_t **argv)
{
    const wchar_t wsl_exe[] = L"\\wsl.exe";
    wchar_t wsl_path[MAX_PATH];
    UINT directory_capacity = ARRAYSIZE(wsl_path) - ARRAYSIZE(wsl_exe) + 1;
    UINT length = GetSystemDirectoryW(wsl_path, directory_capacity);
    if (length == 0 || length >= directory_capacity)
    {
        fwprintf(stderr, L"wsl binary shim: failed to find the Windows system directory\n");
        return 127;
    }
    wcscpy(wsl_path + length, wsl_exe);

    SetConsoleCtrlHandler(ignore_ctrl_c, TRUE);

    wchar_t *command_line = build_command_line(wsl_path, argc, argv);
    if (!command_line)
    {
        fwprintf(stderr, L"wsl binary shim: failed to allocate command line\n");
        return 127;
    }

    STARTUPINFOW startup = {
        .cb = sizeof(startup),
        .dwFlags = STARTF_USESTDHANDLES,
        .hStdInput = GetStdHandle(STD_INPUT_HANDLE),
        .hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE),
        .hStdError = GetStdHandle(STD_ERROR_HANDLE),
    };

    PROCESS_INFORMATION process = { 0 };
    DWORD creation_flags = GetConsoleWindow() ? 0 : CREATE_NO_WINDOW;
    BOOL started = CreateProcessW(
        wsl_path,
        command_line,
        NULL,
        NULL,
        TRUE,
        creation_flags,
        NULL,
        NULL,
        &startup,
        &process);
    DWORD error = started ? ERROR_SUCCESS : GetLastError();

    free(command_line);
    if (!started)
    {
        fwprintf(stderr, L"wsl binary shim: failed to start wsl.exe (%lu)\n", error);
        return 127;
    }

    CloseHandle(process.hThread);
    WaitForSingleObject(process.hProcess, INFINITE);

    DWORD exit_code = 127;
    GetExitCodeProcess(process.hProcess, &exit_code);
    CloseHandle(process.hProcess);
    return (int)exit_code;
}
