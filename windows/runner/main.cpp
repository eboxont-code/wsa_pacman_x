#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "flutter_window.h"
#include "utils.h"

#include <bitsdojo_window_windows/bitsdojo_window_plugin.h>
auto bdw = bitsdojo_window_configure(BDW_CUSTOM_FRAME | BDW_HIDE_ON_STARTUP);

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  
  //Prevent conosole instances from popping up when running a process with Process.run after launching the executable
  //Solution: https://github.com/flutter/flutter/issues/47891#issuecomment-708850435
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {CreateAndAttachConsole();} else {
    STARTUPINFO si = { 0 };
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;

    PROCESS_INFORMATION pi = { 0 };
    WCHAR lpszCmd[MAX_PATH] = L"cmd.exe";
    if (::CreateProcess(NULL, lpszCmd, NULL, NULL, FALSE, CREATE_NEW_CONSOLE | CREATE_NO_WINDOW, NULL, NULL, &si, &pi)) {
      do {
        if (::AttachConsole(pi.dwProcessId)) {
          ::TerminateProcess(pi.hProcess, 0);
          break;
        }
      } while (ERROR_INVALID_HANDLE == GetLastError());
      ::CloseHandle(pi.hProcess);
      ::CloseHandle(pi.hThread);
    }
  }
  
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();
  const bool is_main_manager_window = command_line_arguments.empty();

  // The main manager remains alive in the notification area after its window
  // is closed. Re-launching it must restore that existing window, not create
  // another manager process and tray icon. File-association helper windows
  // have command-line arguments and intentionally remain separate.
  HANDLE manager_instance_mutex = nullptr;
  if (is_main_manager_window) {
    ::SetLastError(ERROR_SUCCESS);
    manager_instance_mutex = ::CreateMutexW(
        nullptr, FALSE, L"Local\\WSA.PacMan.MainManager.v1");
    const DWORD mutex_error = ::GetLastError();
    if (manager_instance_mutex != nullptr &&
        mutex_error == ERROR_ALREADY_EXISTS) {
      ::PostMessageW(HWND_BROADCAST,
                     Win32Window::GetActivateExistingManagerMessage(), 0, 0);
      ::CloseHandle(manager_instance_mutex);
      ::CoUninitialize();
      return EXIT_SUCCESS;
    }
    if (manager_instance_mutex == nullptr) {
      ::OutputDebugStringW(
          L"WSA PacMan: could not create the single-instance mutex.\n");
    }
  }

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  window.SetQuitOnClose(true);
  // The manager stays resident in the tray. File-association APK/XAPK helper
  // windows are temporary and should close normally when their install ends.
  window.SetCloseToTray(is_main_manager_window);

  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.CreateAndShow(L"wsa_pacman", origin, size)) {
    return EXIT_FAILURE;
  }

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (manager_instance_mutex != nullptr) {
    ::CloseHandle(manager_instance_mutex);
  }
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
