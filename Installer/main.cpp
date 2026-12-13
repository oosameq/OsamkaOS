#include <windows.h>
#include <shellapi.h>
#include <commdlg.h>
#include <filesystem>
#include <cwchar>
#include <cwctype>
#include <string>
#include <array>
#include <algorithm>
namespace {
constexpr COLORREF bg=RGB(9,11,25),fg=RGB(237,242,255),accent=RGB(57,198,255);
constexpr int nextId=101,backId=102,closeId=103,homeId=104,proId=105,updateId=106,userId=107,infoId=108,isoId=109,browseId=110,usbId=111,downloadId=112,usbHelpId=113,netId=114;
HWND nextButton,backButton,closeButton,homeButton,proButton,updateButton,userBox,infoButton,isoBox,browseButton,usbButton,downloadButton,usbHelpButton,netButton;
HFONT font,headline,smallFont;
HBRUSH brush;
int page=0;
bool pro=false,updates=true;
std::wstring username,isoPath;
bool usb=false;
const wchar_t* titles[]={L"Witaj w OsamkaOS",L"Wybierz system",L"Konto lokalne",L"Optymalizacja",L"Weryfikacja",L"Control i personalizacja",L"Zakończenie"};
const wchar_t* descriptions[]={L"Windows 10 22H2 | x64 | Gaming Edition\nWydajność. Minimalizm. Kontrola.",L"Źródło: oryginalny obraz ISO Windows 10 22H2 x64.\nAktualizacje: KB5143583 (19045.7943), .NET KB5137288 / KB5137285.\nPakiety pobierane oddzielnie. Wymagane uprawnienia ESU.",L"Podaj nazwę lokalnego konta.\nTo jest plan konfiguracji; konto nie zostanie utworzone.",L"Plan: usuwanie zbędnych aplikacji, RAM, zasilanie,\nefekty wizualne, prywatność, Chrome.\nSilnik wykonawczy nie jest jeszcze dostępny.",L"Brak wykonanych operacji. To wersja testowa interfejsu.",L"Plan: OsamkaOS Control, historia zmian, tapeta i motyw.",L"Zakończono podgląd konfiguracji.\nNie zmieniono systemu ani plików ISO."};
void visible(HWND h,bool show){ShowWindow(h,show?SW_SHOW:SW_HIDE);}
void refresh(HWND w){
 visible(homeButton,page==1);visible(proButton,page==1);visible(updateButton,page==1);visible(infoButton,page==1);
 for(HWND h:{isoBox,browseButton,usbButton,downloadButton,usbHelpButton,netButton})visible(h,page==1);
 EnableWindow(downloadButton,SendMessageW(updateButton,BM_GETCHECK,0,0)==BST_CHECKED);
 EnableWindow(usbHelpButton,SendMessageW(usbButton,BM_GETCHECK,0,0)==BST_CHECKED);
 visible(userBox,page==2);EnableWindow(backButton,page>0);
 SetWindowTextW(nextButton,page==6?L"Zamknij":L"Dalej >");
 InvalidateRect(w,nullptr,TRUE);
}
void layout(HWND w){
 RECT r{};GetClientRect(w,&r);
 int x=r.right/3,y=r.bottom/2, width=r.right-x-48;
 MoveWindow(closeButton,r.right-100,18,80,40,TRUE);
 MoveWindow(backButton,x,r.bottom-76,140,48,TRUE);
 MoveWindow(nextButton,r.right-210,r.bottom-76,162,48,TRUE);
 int row=std::max(28,std::min(40,(static_cast<int>(r.bottom)-y-88)/5));
 MoveWindow(isoBox,x,y,width-155,row,TRUE);
 MoveWindow(browseButton,x+width-145,y,145,row,TRUE);
 MoveWindow(homeButton,x,y+row+4,width/2-8,row,TRUE);
 MoveWindow(proButton,x+width/2,y+row+4,width/2-8,row,TRUE);
 MoveWindow(updateButton,x,y+2*(row+4),width,row,TRUE);
 MoveWindow(infoButton,x,y+3*(row+4),width/3-6,row,TRUE);
 MoveWindow(downloadButton,x+width/3,y+3*(row+4),width/3-6,row,TRUE);
 MoveWindow(netButton,x+2*width/3,y+3*(row+4),width/3-6,row,TRUE);
 MoveWindow(usbButton,x,y+4*(row+4),width/2-8,row,TRUE);
 MoveWindow(usbHelpButton,x+width/2,y+4*(row+4),width/2-8,row,TRUE);
 MoveWindow(userBox,x,y,width,40,TRUE);
}
HWND child(HWND w,const wchar_t* cls,const wchar_t* name,DWORD style,int id){
 HWND h=CreateWindowExW(0,cls,name,WS_CHILD|WS_TABSTOP|style,0,0,0,0,w,reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),GetModuleHandleW(nullptr),nullptr);
 if(h)SendMessageW(h,WM_SETFONT,reinterpret_cast<WPARAM>(font),TRUE);return h;
}
bool selectIso(HWND w){
 wchar_t path[32768]{};
 OPENFILENAMEW dialog{};dialog.lStructSize=sizeof(dialog);dialog.hwndOwner=w;dialog.lpstrFilter=L"Windows ISO (*.iso)\0*.iso\0\0";dialog.lpstrFile=path;dialog.nMaxFile=32768;dialog.Flags=OFN_FILEMUSTEXIST|OFN_PATHMUSTEXIST|OFN_NOCHANGEDIR|OFN_DONTADDTORECENT;
 if(!GetOpenFileNameW(&dialog))return false;
 isoPath=path;SetWindowTextW(isoBox,path);return true;
}
bool validIso(){
 if(isoPath.empty())return false;
 DWORD attrs=GetFileAttributesW(isoPath.c_str());
 if(attrs==INVALID_FILE_ATTRIBUTES||(attrs&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT)))return false;
 auto ext=std::filesystem::path(isoPath).extension().wstring();
 std::transform(ext.begin(),ext.end(),ext.begin(),[](wchar_t c){return static_cast<wchar_t>(std::towlower(c));});
 return ext==L".iso";
}
void openUpdateDownloader(HWND w){
 wchar_t exe[32768]{};DWORD len=GetModuleFileNameW(nullptr,exe,32768);
 if(!len||len>=32768)return;
 auto script=std::filesystem::path(exe).parent_path()/L"Updates"/L"Download-LCU.ps1";
 if(GetFileAttributesW(script.c_str())==INVALID_FILE_ATTRIBUTES){MessageBoxW(w,L"Brak modułu pobierania. Rozpakuj całą paczkę OsamkaOS.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return;}
 wchar_t sys[MAX_PATH]{};UINT n=GetSystemDirectoryW(sys,MAX_PATH);if(!n||n>=MAX_PATH)return;
 auto ps=std::filesystem::path(sys)/L"WindowsPowerShell"/L"v1.0"/L"powershell.exe";
 auto args=L"-NoLogo -NoProfile -NoExit -File \""+script.wstring()+L"\"";
 if(reinterpret_cast<INT_PTR>(ShellExecuteW(w,L"open",ps.c_str(),args.c_str(),nullptr,SW_SHOWNORMAL))<=32)MessageBoxW(w,L"Nie udało się uruchomić modułu.",L"OsamkaOS",MB_OK|MB_ICONERROR);
}
void prepareUsb(HWND w){
 if(!validIso()){MessageBoxW(w,L"Najpierw wybierz oryginalny plik ISO.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return;}
 if(MessageBoxW(w,L"Moduł przygotowuje nośnik z oryginalnym Windows. Wymaga pustego pendrive'a FAT32 i potwierdzenia jego litery. Nie formatuje dysków ani nie integruje jeszcze OsamkaOS. Kontynuować?",L"OsamkaOS / USB",MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2)!=IDYES)return;
 wchar_t exe[32768]{};DWORD len=GetModuleFileNameW(nullptr,exe,32768);if(!len||len>=32768)return;
 auto script=std::filesystem::path(exe).parent_path()/L"USB"/L"Prepare-InstallUSB.ps1";
 if(GetFileAttributesW(script.c_str())==INVALID_FILE_ATTRIBUTES){MessageBoxW(w,L"Brak modułu USB. Rozpakuj całą paczkę.",L"OsamkaOS",MB_OK|MB_ICONERROR);return;}
 wchar_t sys[MAX_PATH]{};UINT n=GetSystemDirectoryW(sys,MAX_PATH);if(!n||n>=MAX_PATH)return;
 auto ps=std::filesystem::path(sys)/L"WindowsPowerShell"/L"v1.0"/L"powershell.exe";
 auto args=L"-NoLogo -NoProfile -NoExit -File \""+script.wstring()+L"\" -SourceIso \""+isoPath+L"\" -Apply";
 if(reinterpret_cast<INT_PTR>(ShellExecuteW(w,L"runas",ps.c_str(),args.c_str(),nullptr,SW_SHOWNORMAL))<=32)MessageBoxW(w,L"Nie uruchomiono modułu USB.",L"OsamkaOS",MB_OK|MB_ICONWARNING);
}
bool validName(const std::wstring& s){
 if(s.empty()||s.size()>20||s.front()==L' '||s.back()==L' '||s==L"."||s==L"..")return false;
 return s.find_first_of(L"\"/\\[]:;|=,+*?<>@")==std::wstring::npos&&s.find_first_not_of(L". ")!=std::wstring::npos;
}
void draw(HDC dc,RECT r,const wchar_t* s,HFONT f,COLORREF c){
 SelectObject(dc,f);SetTextColor(dc,c);SetBkMode(dc,TRANSPARENT);DrawTextW(dc,s,-1,&r,DT_LEFT|DT_WORDBREAK|DT_NOPREFIX);
}
LRESULT CALLBACK proc(HWND w,UINT m,WPARAM wp,LPARAM lp){
 switch(m){
 case WM_CREATE:{
  brush=CreateSolidBrush(bg);
  font=CreateFontW(-20,0,0,0,FW_NORMAL,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  headline=CreateFontW(-42,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  smallFont=CreateFontW(-17,0,0,0,FW_NORMAL,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  nextButton=child(w,L"BUTTON",L"Dalej >",BS_PUSHBUTTON,nextId);
  backButton=child(w,L"BUTTON",L"Wstecz",BS_PUSHBUTTON,backId);
  closeButton=child(w,L"BUTTON",L"Anuluj",BS_PUSHBUTTON,closeId);
  homeButton=child(w,L"BUTTON",L"Windows 10 Home",BS_AUTORADIOBUTTON|WS_GROUP,homeId);
  proButton=child(w,L"BUTTON",L"Windows 10 Pro",BS_AUTORADIOBUTTON,proId);
  updateButton=child(w,L"BUTTON",L"Zainstaluj z aktualizacjami",BS_AUTOCHECKBOX|WS_GROUP,updateId);
  userBox=child(w,L"EDIT",L"",WS_BORDER|ES_AUTOHSCROLL,userId);
  infoButton=child(w,L"BUTTON",L"Katalog LCU",BS_PUSHBUTTON,infoId);
  isoBox=child(w,L"EDIT",L"Wybierz pobrany plik ISO",WS_BORDER|ES_READONLY|ES_AUTOHSCROLL,isoId);
  browseButton=child(w,L"BUTTON",L"Wybierz ISO...",BS_PUSHBUTTON,browseId);
  usbButton=child(w,L"BUTTON",L"Instalacja przez USB",BS_AUTOCHECKBOX,usbId);
  usbHelpButton=child(w,L"BUTTON",L"Przygotuj USB...",BS_PUSHBUTTON,usbHelpId);
  downloadButton=child(w,L"BUTTON",L"Pobierz pakiety",BS_PUSHBUTTON,downloadId);
  netButton=child(w,L"BUTTON",L"Pakiety .NET",BS_PUSHBUTTON,netId);
  if(!isoBox||!browseButton||!usbButton||!usbHelpButton||!downloadButton||!netButton)return -1;
  if(!nextButton||!backButton||!closeButton||!homeButton||!proButton||!updateButton||!userBox||!infoButton)return -1;
  SendMessageW(homeButton,BM_SETCHECK,BST_CHECKED,0);
  SendMessageW(updateButton,BM_SETCHECK,BST_CHECKED,0);
  SendMessageW(userBox,EM_SETLIMITTEXT,20,0);
  layout(w);refresh(w);return 0;
 }
 case WM_SIZE:if(nextButton)layout(w);return 0;
 case WM_CTLCOLORBTN:case WM_CTLCOLORSTATIC:{HDC dc=reinterpret_cast<HDC>(wp);SetTextColor(dc,fg);SetBkColor(dc,bg);return reinterpret_cast<LRESULT>(brush);}
 case WM_PAINT:{
  PAINTSTRUCT ps{};HDC dc=BeginPaint(w,&ps);RECT r{};GetClientRect(w,&r);FillRect(dc,&r,brush);
  int x=r.right/3;
  draw(dc,{32,32,x-12,96},L"OSAMKAOS",headline,accent);
  draw(dc,{32,100,x-12,140},L"SETUP / 0.1.0 ALPHA",smallFont,fg);
  for(int i=0;i<7;++i)draw(dc,{32,180+i*54,x-10,230+i*54},titles[i],font,i==page?accent:fg);
  draw(dc,{x,115,r.right-48,190},titles[page],headline,fg);
  draw(dc,{x,210,r.right-48,r.bottom/2},descriptions[page],font,fg);
  if(page==6){auto plan=std::wstring(L"Edycja: ")+(pro?L"Pro":L"Home")+L" | Aktualizacje: "+(updates?L"tak":L"nie")+L" | USB: "+(usb?L"tak":L"nie");draw(dc,{x,r.bottom/2,r.right-48,r.bottom-90},plan.c_str(),font,accent);}
  EndPaint(w,&ps);return 0;
 }
 case WM_COMMAND:if(HIWORD(wp)==BN_CLICKED){
  switch(LOWORD(wp)){
  case closeId:SendMessageW(w,WM_CLOSE,0,0);return 0;
  case backId:if(page>0)--page;refresh(w);return 0;
  case browseId:selectIso(w);return 0;
  case updateId:refresh(w);return 0;
  case downloadId:openUpdateDownloader(w);return 0;
  case netId:ShellExecuteW(w,L"open",L"https://www.catalog.update.microsoft.com/Search.aspx?q=KB5139773+22H2",nullptr,nullptr,SW_SHOWNORMAL);return 0;
  case usbId:refresh(w);return 0;
  case usbHelpId:prepareUsb(w);return 0;
  case infoId:ShellExecuteW(w,L"open",L"https://catalog.update.microsoft.com/ScopedViewInline.aspx?updateid=a368a53d-af28-419a-ad82-bb5fa8017069",nullptr,nullptr,SW_SHOWNORMAL);return 0;
  case nextId:
   if(page==6){DestroyWindow(w);return 0;}
   if(page==1){if(!validIso()){MessageBoxW(w,L"Najpierw wybierz istniejący plik ISO. Pełna weryfikacja SHA-256 nastąpi przed budową obrazu.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return 0;}usb=SendMessageW(usbButton,BM_GETCHECK,0,0)==BST_CHECKED;pro=SendMessageW(proButton,BM_GETCHECK,0,0)==BST_CHECKED;updates=SendMessageW(updateButton,BM_GETCHECK,0,0)==BST_CHECKED;}
   if(page==2){wchar_t name[21]{};GetWindowTextW(userBox,name,21);if(!validName(name)){MessageBoxW(w,L"Wprowadź poprawną nazwę konta (1–20 znaków).",L"OsamkaOS",MB_OK|MB_ICONWARNING);return 0;}username=name;}
   ++page;refresh(w);return 0;
  }
 }break;
 case WM_CLOSE:if(MessageBoxW(w,L"Zamknąć podgląd konfiguracji?",L"OsamkaOS",MB_YESNO|MB_ICONQUESTION)==IDYES)DestroyWindow(w);return 0;
 case WM_DESTROY:DeleteObject(font);DeleteObject(headline);DeleteObject(smallFont);DeleteObject(brush);PostQuitMessage(0);return 0;
 }
 return DefWindowProcW(w,m,wp,lp);
}
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int){
 SetProcessDPIAware();
 WNDCLASSW cls{};cls.hInstance=instance;cls.lpfnWndProc=proc;cls.hCursor=LoadCursorW(nullptr,IDC_ARROW);cls.lpszClassName=L"OsamkaOSV2";
 if(!RegisterClassW(&cls))return 1;
 HWND w=CreateWindowExW(WS_EX_APPWINDOW,cls.lpszClassName,L"OsamkaOS Setup",WS_POPUP|WS_CLIPCHILDREN,0,0,GetSystemMetrics(SM_CXSCREEN),GetSystemMetrics(SM_CYSCREEN),nullptr,nullptr,instance,nullptr);
 if(!w)return 2;
 ShowWindow(w,SW_SHOW);UpdateWindow(w);MSG msg{};
 while(GetMessageW(&msg,nullptr,0,0)>0){if(!IsDialogMessageW(w,&msg)){TranslateMessage(&msg);DispatchMessageW(&msg);}}
 return 0;
}
