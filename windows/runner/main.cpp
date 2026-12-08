#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <cwchar>

#include "flutter_window.h"
#include "utils.h"

#ifndef _DEBUG
namespace {

// Nome da trava de instância única (por sessão do Windows).
constexpr const wchar_t kSingleInstanceMutex[] = L"Local\\GestorUFU.InstanciaUnica";

// Traz para a frente a janela principal da instância que já está aberta.
BOOL CALLBACK FocusExistingWindow(HWND hwnd, LPARAM) {
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  if (pid == ::GetCurrentProcessId()) return TRUE;
  // Só janelas que a pessoa vê (ou minimizadas): nunca reexibe uma oculta.
  if (!::IsWindowVisible(hwnd) && !::IsIconic(hwnd)) return TRUE;
  wchar_t class_name[64] = {};
  if (!::GetClassNameW(hwnd, class_name, 64) ||
      wcscmp(class_name, L"FLUTTER_RUNNER_WIN32_WINDOW") != 0) {
    return TRUE;
  }
  wchar_t title[256] = {};
  ::GetWindowTextW(hwnd, title, 256);
  if (wcsncmp(title, L"Gestor UFU", 10) != 0) return TRUE;
  if (::IsIconic(hwnd)) ::ShowWindow(hwnd, SW_RESTORE);
  ::SetForegroundWindow(hwnd);
  return FALSE;
}

}  // namespace
#endif

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
#ifndef _DEBUG
  // Uma instância por sessão: duas cópias gravariam o mesmo banco (cada uma
  // com sua cópia em memória, a última apaga a outra) e o Agente de IA agiria
  // numa janela enquanto a pessoa olha a outra. A segunda cópia só traz a
  // primeira para a frente. Em Debug (flutter run) a trava fica desligada.
  HANDLE single_instance = ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutex);
  if (single_instance != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    ::EnumWindows(FocusExistingWindow, 0);
    ::CloseHandle(single_instance);
    return EXIT_SUCCESS;
  }
#endif
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  // Mantém a renderização independente das chamadas nativas dos plugins.
  project.set_ui_thread_policy(flutter::UIThreadPolicy::RunOnSeparateThread);

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Gestor UFU", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
