#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <filesystem>
#include <string>
#include <vector>
#include <algorithm>
#include <cwctype>
#include <objbase.h>
#include <tlhelp32.h>
#include <sstream>
#include <iomanip>
namespace {
namespace fs=std::filesystem;
constexpr int refreshId=101,restoreId=102,configureId=103,themeId=104,wallpaperId=105,visualId=106,updatesId=107,listId=108,diagnosticId=109;
HWND listBox,detailBox,statusBox,refreshButton,restoreButton,configureButton,themeButton,wallpaperButton,visualButton,updatesButton,diagnosticButton;
HFONT font,headingFont;
HWND heading;
constexpr UINT_PTR cpuTimer=19;
ULONGLONG idleBefore=0,kernelBefore=0,userBefore=0;
bool diagnosticPending=false;
std::wstring diagnosticText;
HBRUSH bg;
struct Report{fs::path file;std::wstring label;bool machine;bool restorable;};
std::vector<Report> reports;
fs::path appDir,windowsDir;
constexpr COLORREF background=RGB(12,19,34),foreground=RGB(230,241,255);
fs::path known(REFKNOWNFOLDERID id){
 PWSTR p=nullptr;
 if(FAILED(SHGetKnownFolderPath(id,KF_FLAG_DEFAULT,nullptr,&p)))return {};
 fs::path result(p);CoTaskMemFree(p);return result;
}
bool regular(const fs::path& p){
 DWORD a=GetFileAttributesW(p.c_str());return a!=INVALID_FILE_ATTRIBUTES&&!(a&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT));
}
bool directory(const fs::path& p){
 DWORD a=GetFileAttributesW(p.c_str());return a!=INVALID_FILE_ATTRIBUTES&&(a&FILE_ATTRIBUTE_DIRECTORY)&&!(a&FILE_ATTRIBUTE_REPARSE_POINT);
}
bool validId(const std::wstring& s){return s.size()==32&&std::all_of(s.begin(),s.end(),[](wchar_t c){return (c>=L'0'&&c<=L'9')||(c>=L'a'&&c<=L'f');});}
void scan(const fs::path& root,const std::wstring& prefix,const wchar_t* name,const wchar_t* label,bool machine,bool restore){
 if(root.empty()||!directory(root))return;
 std::error_code ec;
 for(fs::directory_iterator it(root,fs::directory_options::skip_permission_denied,ec),end;!ec&&it!=end&&reports.size()<250;it.increment(ec)){
  const auto dir=it->path();auto n=dir.filename().wstring();
  if(!n.starts_with(prefix)||!validId(n.substr(prefix.size()))||!directory(dir))continue;
  auto file=dir/name;if(!regular(file))continue;
  reports.push_back({file,std::wstring(label)+L" | "+n.substr(prefix.size(),8),machine,restore});
 }
}
std::wstring readText(const fs::path& file){
 HANDLE h=CreateFileW(file.c_str(),GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE|FILE_SHARE_DELETE,nullptr,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL|FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
 if(h==INVALID_HANDLE_VALUE)return L"Brak dostępu do raportu. Raporty systemowe mogą wymagać uprawnień administratora.";
 BY_HANDLE_FILE_INFORMATION info{};LARGE_INTEGER size{};
 if(!GetFileInformationByHandle(h,&info)||(info.dwFileAttributes&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT))||!GetFileSizeEx(h,&size)||size.QuadPart<=0||size.QuadPart>1024*1024){CloseHandle(h);return L"Nieprawidłowy rozmiar lub typ raportu.";}
 std::vector<char> bytes(static_cast<size_t>(size.QuadPart));DWORD read=0;
 BOOL ok=ReadFile(h,bytes.data(),static_cast<DWORD>(bytes.size()),&read,nullptr);CloseHandle(h);
 if(!ok||read!=bytes.size())return L"Nie udało się odczytać kompletnego raportu.";
 size_t start=0;if(bytes.size()>=3&&static_cast<unsigned char>(bytes[0])==0xEF&&static_cast<unsigned char>(bytes[1])==0xBB&&static_cast<unsigned char>(bytes[2])==0xBF)start=3;
 int count=static_cast<int>(bytes.size()-start);
 int n=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,bytes.data()+start,count,nullptr,0);
 if(!n)return L"Raport nie jest poprawnym tekstem UTF-8.";
 std::wstring out(static_cast<size_t>(n),L'\0');MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,bytes.data()+start,count,out.data(),n);
 std::wstring display;display.reserve(out.size()+128);
 for(wchar_t c:out){if(c==L'\n'&&(display.empty()||display.back()!=L'\r'))display+=L'\r';display+=c==L'\0'?L' ':c;}
 return display;
}
const Report* selected(){
 LRESULT i=SendMessageW(listBox,LB_GETCURSEL,0,0);
 return i==LB_ERR||static_cast<size_t>(i)>=reports.size()?nullptr:&reports[static_cast<size_t>(i)];
}
void showReport(){
 if(diagnosticPending){KillTimer(GetParent(listBox),cpuTimer);diagnosticPending=false;EnableWindow(diagnosticButton,TRUE);}
 auto r=selected();EnableWindow(restoreButton,r&&r->restorable);
 SetWindowTextW(detailBox,r?readText(r->file).c_str():L"Wybierz raport po lewej. Zapisany status nie jest pomiarem aktualnej wydajności.");
}
void refresh(){
 if(diagnosticPending){KillTimer(GetParent(listBox),cpuTimer);diagnosticPending=false;EnableWindow(diagnosticButton,TRUE);}
 reports.clear();SendMessageW(listBox,LB_RESETCONTENT,0,0);
 auto local=known(FOLDERID_LocalAppData),common=known(FOLDERID_ProgramData);
 scan(local,L"OsamkaOS-profile-",L"USER-PROFILE-REPORT.json",L"Profil użytkownika",false,true);
 scan(local,L"OsamkaOS-firstlogon-",L"FIRST-LOGON-REPORT.json",L"Pierwsze logowanie",false,false);
 scan(local,L"OsamkaOS-app-",L"APP-REMOVAL-REPORT.json",L"Usuwanie aplikacji",false,false);
 scan(common,L"OsamkaOS-performance-",L"PERFORMANCE-REPORT.json",L"RAM / CPU / zasilanie",true,true);
 scan(common,L"OsamkaOS-chrome-",L"CHROME-REPORT.json",L"Instalacja Chrome",true,false);
 scan(common,L"OsamkaOS-maintenance-",L"MAINTENANCE-REPORT.json",L"Punkt przywracania i usługi",true,false);
 scan(common,L"OsamkaOS-features-",L"FEATURES-REPORT.json",L"Funkcje opcjonalne",true,false);
 scan(common,L"OsamkaOS-bitlocker-",L"BITLOCKER-REPORT.json",L"BitLocker",true,false);
 scan(local,L"OsamkaOS-wallpaper-",L"WALLPAPER-REPORT.json",L"Tapeta OsamkaOS",false,false);
 scan(local,L"OsamkaOS-verify-",L"INSTALL-VERIFICATION.json",L"Weryfikacja instalacji",false,false);
 scan(local,L"OsamkaOS-firstlogon-",L"OO-COMPARISON.json",L"O&O — porównanie CFG",false,false);
 for(const auto& r:reports)SendMessageW(listBox,LB_ADDSTRING,0,reinterpret_cast<LPARAM>(r.label.c_str()));
 auto status=L"Raporty: "+std::to_wstring(reports.size())+L" | Wersja 0.1.0 alpha | Bez usług w tle";
 SetWindowTextW(statusBox,status.c_str());
 if(!reports.empty())SendMessageW(listBox,LB_SETCURSEL,0,0);
 showReport();
}
ULONGLONG ticks(FILETIME t){ULARGE_INTEGER v{};v.LowPart=t.dwLowDateTime;v.HighPart=t.dwHighDateTime;return v.QuadPart;}
bool cpuSnapshot(ULONGLONG& idle,ULONGLONG& kernel,ULONGLONG& user){
 FILETIME i{},k{},u{};if(!GetSystemTimes(&i,&k,&u))return false;
 idle=ticks(i);kernel=ticks(k);user=ticks(u);return true;
}
std::wstring osValue(const wchar_t* name){
 wchar_t buf[256]{};DWORD bytes=sizeof(buf);
 if(RegGetValueW(HKEY_LOCAL_MACHINE,L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion",name,RRF_RT_REG_SZ|RRF_SUBKEY_WOW6464KEY,nullptr,buf,&bytes)!=ERROR_SUCCESS)return L"nieznana";
 return buf;
}
void finishDiagnostic(HWND w){
 KillTimer(w,cpuTimer);diagnosticPending=false;EnableWindow(diagnosticButton,TRUE);
 ULONGLONG i=0,k=0,u=0;
 std::wostringstream out;out<<diagnosticText;
 if(cpuSnapshot(i,k,u)&&i>=idleBefore&&k>=kernelBefore&&u>=userBefore){
  const auto total=(k-kernelBefore)+(u-userBefore),idle=i-idleBefore;
  if(total&&idle<=total)out<<L"Obciążenie CPU (próbka): "<<std::fixed<<std::setprecision(1)<<100.0*static_cast<double>(total-idle)/static_cast<double>(total)<<L"%\r\n";
  else out<<L"Obciążenie CPU: brak poprawnej próbki.\r\n";
 }else out<<L"Obciążenie CPU: pomiar niedostępny.\r\n";
 out<<L"\r\nTo pomiar chwilowy, nie benchmark FPS. Na systemach z wieloma grupami procesorów próbka CPU może obejmować tylko grupę bieżącego wątku.";
 SetWindowTextW(detailBox,out.str().c_str());
}
void diagnose(HWND w){
 if(diagnosticPending)return;
 SendMessageW(listBox,LB_SETCURSEL,static_cast<WPARAM>(-1),0);EnableWindow(restoreButton,FALSE);
 std::wostringstream out;out<<std::fixed<<std::setprecision(2);
 SYSTEMTIME now{};GetLocalTime(&now);
 out<<L"DIAGNOSTYKA / POMIAR NA ŻĄDANIE\r\n"<<now.wYear<<L"-"<<std::setw(2)<<std::setfill(L'0')<<now.wMonth<<L"-"<<std::setw(2)<<now.wDay<<L" "<<std::setw(2)<<now.wHour<<L":"<<std::setw(2)<<now.wMinute<<L":"<<std::setw(2)<<now.wSecond<<L"\r\n\r\n";
 DWORD ubr=0,bytes=sizeof(ubr);
 out<<L"Windows: "<<osValue(L"ProductName")<<L"\r\nWersja: "<<osValue(L"DisplayVersion")<<L" / "<<osValue(L"CurrentBuildNumber");
 if(RegGetValueW(HKEY_LOCAL_MACHINE,L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion",L"UBR",RRF_RT_REG_DWORD|RRF_SUBKEY_WOW6464KEY,nullptr,&ubr,&bytes)==ERROR_SUCCESS)out<<L"."<<ubr;
 out<<L"\r\n";
 MEMORYSTATUSEX mem{};mem.dwLength=sizeof(mem);
 constexpr double gib=1073741824.0;
 if(GlobalMemoryStatusEx(&mem)){
  out<<L"RAM fizyczny: "<<static_cast<double>(mem.ullTotalPhys)/gib<<L" GiB\r\n";
  out<<L"RAM dostępny: "<<static_cast<double>(mem.ullAvailPhys)/gib<<L" GiB\r\n";
  out<<L"RAM obciążenie: "<<mem.dwMemoryLoad<<L"%\r\n";
 }else out<<L"RAM: brak danych.\r\n";
 auto processors=GetActiveProcessorCount(ALL_PROCESSOR_GROUPS);
 if(processors)out<<L"Procesory logiczne: "<<processors<<L"\r\n";
 HANDLE snap=CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0);
 if(snap!=INVALID_HANDLE_VALUE){
  PROCESSENTRY32W pe{};pe.dwSize=sizeof(pe);DWORD count=0;
  if(Process32FirstW(snap,&pe)){do{++count;}while(Process32NextW(snap,&pe));out<<L"Procesy (migawka): "<<count<<L"\r\n";}
  else out<<L"Procesy: brak danych.\r\n";
  CloseHandle(snap);
 }else out<<L"Procesy: brak danych.\r\n";
 ULARGE_INTEGER available{},total{},free{};
 auto root=windowsDir.root_path();
 if(GetDiskFreeSpaceExW(root.c_str(),&available,&total,&free))out<<L"Dysk systemowy: "<<static_cast<double>(free.QuadPart)/gib<<L" / "<<static_cast<double>(total.QuadPart)/gib<<L" GiB wolne\r\n";
 else out<<L"Dysk systemowy: brak danych.\r\n";
 out<<L"Czas działania systemu: "<<GetTickCount64()/60000<<L" min\r\n";
 diagnosticText=out.str();
 if(cpuSnapshot(idleBefore,kernelBefore,userBefore)&&SetTimer(w,cpuTimer,1000,nullptr)){
  diagnosticPending=true;EnableWindow(diagnosticButton,FALSE);
  SetWindowTextW(detailBox,(diagnosticText+L"Obciążenie CPU: pomiar 1 s...").c_str());
 }else SetWindowTextW(detailBox,(diagnosticText+L"Obciążenie CPU: niedostępne.").c_str());
}
void notify(HWND w,const wchar_t* text){MessageBoxW(w,text,L"OsamkaOS Control",MB_OK|MB_ICONINFORMATION);}
void launch(HWND w,const wchar_t* verb,const std::wstring& target,const std::wstring& args=L""){
 if(reinterpret_cast<INT_PTR>(ShellExecuteW(w,verb,target.c_str(),args.empty()?nullptr:args.c_str(),nullptr,SW_SHOWNORMAL))<=32)notify(w,L"Nie udało się uruchomić wybranej funkcji.");
}
fs::path module(const wchar_t* name){
 // Prefer the installed, administrator-protected payload. Portable scripts are
 // available for user-level operations only, not automatic elevated restore.
 auto installed=windowsDir/L"OsamkaOS"/name;
 if(regular(installed))return installed;
 auto portable=appDir/L"Optimization"/name;
 return regular(portable)?portable:fs::path{};
}
void runScript(HWND w,const wchar_t* name,bool elevated,const std::wstring& extra){
 auto script=module(name);
 if(script.empty()){notify(w,L"Brak modułu. Rozpakuj pełną paczkę lub zbuduj obraz z opcją FirstLogon.");return;}
 if(elevated&&script.parent_path()!=windowsDir/L"OsamkaOS"){notify(w,L"Przywracanie systemowe z GUI wymaga zainstalowanego modułu Windows\\OsamkaOS. W wersji przenośnej użyj ręcznie zaufanego skryptu.");return;}
 auto ps=windowsDir/L"System32"/L"WindowsPowerShell"/L"v1.0"/L"powershell.exe";
 auto args=std::wstring(wcscmp(name,L"Start-GamingControl.ps1")==0?L"-NoLogo -NoProfile -STA -WindowStyle Hidden -File \"":L"-NoLogo -NoProfile -NoExit -File \"")+script.wstring()+L"\""+extra;
 launch(w,elevated?L"runas":L"open",ps.wstring(),args);
}
void restore(HWND w){
 auto r=selected();if(!r||!r->restorable)return;
 if(!regular(r->file)||!directory(r->file.parent_path())){notify(w,L"Raport zmienił się. Odśwież listę.");return;}
 if(MessageBoxW(w,L"Uruchomić moduł przywracania wybranego raportu? W konsoli wymagane będzie dodatkowe potwierdzenie.",L"OsamkaOS Control",MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2)!=IDYES)return;
 runScript(w,r->machine?L"Set-PerformanceProfile.ps1":L"Set-UserProfile.ps1",r->machine,L" -Restore \""+r->file.wstring()+L"\" -Apply");
}
HWND child(HWND w,const wchar_t* cls,const wchar_t* title,DWORD style,int id){
 auto h=CreateWindowExW(0,cls,title,WS_CHILD|WS_VISIBLE|style,0,0,0,0,w,reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),GetModuleHandleW(nullptr),nullptr);
 if(h)SendMessageW(h,WM_SETFONT,reinterpret_cast<WPARAM>(font),TRUE);return h;
}
void layout(HWND w){
 RECT r{};GetClientRect(w,&r);int width=static_cast<int>(r.right),height=static_cast<int>(r.bottom);
 int left=std::max(220,width/3),gap=12,top=102,bottom=height-110;
 MoveWindow(heading,16,12,width-32,40,TRUE);
 MoveWindow(statusBox,16,56,width-32,32,TRUE);
 MoveWindow(listBox,16,top,left-16,bottom-top,TRUE);
 MoveWindow(detailBox,left+gap,top,width-left-gap-16,bottom-top,TRUE);
 HWND buttons[]={refreshButton,restoreButton,configureButton,wallpaperButton,themeButton,visualButton,updatesButton,diagnosticButton};
 int bw=(width-32-3*gap)/4;
 for(int i=0;i<8;++i)MoveWindow(buttons[i],16+(i%4)*(bw+gap),bottom+10+(i/4)*42,bw,36,TRUE);
}
LRESULT CALLBACK proc(HWND w,UINT m,WPARAM wp,LPARAM lp){
 switch(m){
 case WM_CREATE:
  font=CreateFontW(-17,0,0,0,FW_NORMAL,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  bg=CreateSolidBrush(background);
  headingFont=CreateFontW(-30,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  heading=child(w,L"STATIC",L"OSAMKAOS / CONTROL",SS_LEFT,0);
  if(heading)SendMessageW(heading,WM_SETFONT,reinterpret_cast<WPARAM>(headingFont),TRUE);
  statusBox=child(w,L"STATIC",L"",SS_LEFT,0);
  listBox=child(w,L"LISTBOX",L"",WS_TABSTOP|WS_BORDER|WS_VSCROLL|LBS_NOTIFY|LBS_NOINTEGRALHEIGHT,listId);
  detailBox=child(w,L"EDIT",L"",WS_TABSTOP|WS_BORDER|WS_VSCROLL|ES_MULTILINE|ES_READONLY|ES_AUTOVSCROLL,0);
  refreshButton=child(w,L"BUTTON",L"Odśwież raporty",WS_TABSTOP|BS_OWNERDRAW,refreshId);
  restoreButton=child(w,L"BUTTON",L"Przywróć",WS_TABSTOP|BS_OWNERDRAW,restoreId);
  configureButton=child(w,L"BUTTON",L"Optymalizacja",WS_TABSTOP|BS_OWNERDRAW,configureId);
  wallpaperButton=child(w,L"BUTTON",L"Tapeta",WS_TABSTOP|BS_OWNERDRAW,wallpaperId);
  themeButton=child(w,L"BUTTON",L"Motyw",WS_TABSTOP|BS_OWNERDRAW,themeId);
  visualButton=child(w,L"BUTTON",L"Efekty wizualne",WS_TABSTOP|BS_OWNERDRAW,visualId);
  updatesButton=child(w,L"BUTTON",L"Aktualizacja",WS_TABSTOP|BS_OWNERDRAW,updatesId);
  diagnosticButton=child(w,L"BUTTON",L"Diagnostyka",WS_TABSTOP|BS_OWNERDRAW,diagnosticId);
  if(!heading||!diagnosticButton||!statusBox||!listBox||!detailBox||!refreshButton||!restoreButton||!configureButton||!wallpaperButton||!themeButton||!visualButton||!updatesButton)return -1;
  SendMessageW(detailBox,EM_SETLIMITTEXT,1024*1024,0);layout(w);refresh();return 0;
 case WM_TIMER:if(wp==cpuTimer){if(diagnosticPending)finishDiagnostic(w);return 0;}break;
 case WM_DRAWITEM:{
  auto d=reinterpret_cast<const DRAWITEMSTRUCT*>(lp);if(!d||d->CtlType!=ODT_BUTTON)break;
  bool active=d->CtlID==diagnosticId||d->CtlID==configureId,disabled=(d->itemState&ODS_DISABLED)!=0,pressed=(d->itemState&ODS_SELECTED)!=0;
  HBRUSH fill=CreateSolidBrush(disabled?RGB(28,36,49):active?(pressed?RGB(23,110,163):RGB(15,76,125)):(pressed?RGB(42,65,87):RGB(24,38,57)));
  FillRect(d->hDC,&d->rcItem,fill);DeleteObject(fill);
  HBRUSH edge=CreateSolidBrush(active?RGB(57,198,255):RGB(64,85,110));FrameRect(d->hDC,&d->rcItem,edge);DeleteObject(edge);
  wchar_t text[128]{};GetWindowTextW(d->hwndItem,text,128);RECT r=d->rcItem;
  auto old=SelectObject(d->hDC,font);SetBkMode(d->hDC,TRANSPARENT);SetTextColor(d->hDC,disabled?RGB(150,160,174):foreground);DrawTextW(d->hDC,text,-1,&r,DT_CENTER|DT_VCENTER|DT_SINGLELINE|DT_NOPREFIX);SelectObject(d->hDC,old);
  if(d->itemState&ODS_FOCUS){InflateRect(&r,-4,-4);DrawFocusRect(d->hDC,&r);}return TRUE;
 }
 case WM_GETMINMAXINFO:{auto p=reinterpret_cast<MINMAXINFO*>(lp);p->ptMinTrackSize={760,480};return 0;}
 case WM_SIZE:if(listBox)layout(w);return 0;
 case WM_CTLCOLORSTATIC:case WM_CTLCOLOREDIT:case WM_CTLCOLORLISTBOX:{auto dc=reinterpret_cast<HDC>(wp);SetTextColor(dc,reinterpret_cast<HWND>(lp)==heading?RGB(57,198,255):foreground);SetBkColor(dc,background);return reinterpret_cast<LRESULT>(bg);}
 case WM_ERASEBKGND:{RECT r{};GetClientRect(w,&r);FillRect(reinterpret_cast<HDC>(wp),&r,bg);return 1;}
 case WM_COMMAND:
  if(LOWORD(wp)==listId&&HIWORD(wp)==LBN_SELCHANGE){showReport();return 0;}
  if(HIWORD(wp)==BN_CLICKED){
   switch(LOWORD(wp)){
   case diagnosticId:diagnose(w);return 0;
   case refreshId:refresh();return 0;
   case restoreId:restore(w);return 0;
   case configureId:
    if(module(L"Start-GamingControl.ps1").parent_path()!=windowsDir/L"OsamkaOS"){notify(w,L"Konfigurator w GUI wymaga zainstalowanego pakietu FirstLogon. W trybie przenośnym uruchom zaufany skrypt ręcznie.");return 0;}
    runScript(w,L"Start-GamingControl.ps1",false,L" -Manual");return 0;
   case wallpaperId:launch(w,L"open",L"ms-settings:personalization-background");return 0;
   case themeId:launch(w,L"open",L"ms-settings:themes");return 0;
   case visualId:launch(w,L"open",(windowsDir/L"System32"/L"SystemPropertiesPerformance.exe").wstring());return 0;
   case updatesId:
    {int action=MessageBoxW(w,L"Tak: sprawdź i przygotuj pobraną paczkę.\nNie: otwórz kompilacje projektu.\nAnuluj: wróć.",L"OsamkaOS / Aktualizacja",MB_YESNOCANCEL|MB_ICONQUESTION);
     if(action==IDYES)runScript(w,L"Install-OsamkaUpdate.ps1",false,L" -Apply");
     else if(action==IDNO)launch(w,L"open",L"https://github.com/oosameq/OsamkaOS/actions");
     return 0;}
   }
  }break;
 case WM_DESTROY:KillTimer(w,cpuTimer);DeleteObject(headingFont);DeleteObject(font);DeleteObject(bg);PostQuitMessage(0);return 0;
 }
 return DefWindowProcW(w,m,wp,lp);
}
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int){
 SetProcessDPIAware();
 wchar_t exe[32768]{},win[32768]{};
 DWORD a=GetModuleFileNameW(nullptr,exe,32768),b=GetWindowsDirectoryW(win,32768);if(!a||a>=32768||!b||b>=32768)return 1;
 appDir=fs::path(exe).parent_path();windowsDir=win;
 WNDCLASSW cls{};cls.hInstance=instance;cls.lpfnWndProc=proc;cls.hCursor=LoadCursorW(nullptr,IDC_ARROW);cls.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(101));cls.lpszClassName=L"OsamkaOSControl";
 if(!RegisterClassW(&cls))return 2;
 HWND w=CreateWindowExW(0,cls.lpszClassName,L"OsamkaOS Control | 0.1.0 Alpha",WS_OVERLAPPEDWINDOW|WS_CLIPCHILDREN,CW_USEDEFAULT,CW_USEDEFAULT,960,600,nullptr,nullptr,instance,nullptr);
 if(!w)return 3;ShowWindow(w,SW_SHOW);UpdateWindow(w);
 MSG msg{};while(GetMessageW(&msg,nullptr,0,0)>0){if(!IsDialogMessageW(w,&msg)){TranslateMessage(&msg);DispatchMessageW(&msg);}}return 0;
}
