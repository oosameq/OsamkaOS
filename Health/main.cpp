#include <windows.h>
#include <shellapi.h>
#include <filesystem>
#include <string>
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int){
 wchar_t exe[32768]{},sys[MAX_PATH]{};
 DWORD n=GetModuleFileNameW(nullptr,exe,32768);
 UINT k=GetSystemDirectoryW(sys,MAX_PATH);
 if(!n||n>=32768||!k||k>=MAX_PATH)return 1;
 auto script=std::filesystem::path(exe).parent_path()/L"Health-GUI.ps1";
 auto ps=std::filesystem::path(sys)/L"WindowsPowerShell"/L"v1.0"/L"powershell.exe";
 auto args=L"-NoLogo -NoProfile -STA -WindowStyle Hidden -File \""+script.wstring()+L"\"";
 if(GetFileAttributesW(script.c_str())==INVALID_FILE_ATTRIBUTES||reinterpret_cast<INT_PTR>(ShellExecuteW(nullptr,L"open",ps.c_str(),args.c_str(),nullptr,SW_HIDE))<=32){
  MessageBoxW(nullptr,L"Brak modułu Health lub nie można uruchomić PowerShell.",L"OsamkaOS Health",MB_OK|MB_ICONERROR);return 2;
 }
 return 0;
}
