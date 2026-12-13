#include <windows.h>
#include <shellapi.h>
#include <string>
#include <array>
namespace {
constexpr COLORREF bg=RGB(9,11,25),fg=RGB(237,242,255),accent=RGB(57,198,255);
constexpr int nextId=101,backId=102,closeId=103,homeId=104,proId=105,updateId=106,userId=107,infoId=108;
HWND nextButton,backButton,closeButton,homeButton,proButton,updateButton,userBox,infoButton;
HFONT font,headline,smallFont;
HBRUSH brush;
int page=0;
bool pro=false,updates=true;
std::wstring username;
const wchar_t* titles[]={L"Witaj w OsamkaOS",L"Wybierz system",L"Konto lokalne",L"Optymalizacja",L"Weryfikacja",L"Control i personalizacja",L"Zakończenie"};
const wchar_t* descriptions[]={L"Windows 10 22H2 | x64 | Gaming Edition\nWydajność. Minimalizm. Kontrola.",L"Wybierz edycję zgodną z licencją.\nDocelowa kompilacja: 19045.7943 (KB5143583, 10.12.2026).\nAktualizacje .NET: zależnie od wersji 4.8 lub 4.8.1.\nWymagane odpowiednie uprawnienia ESU.",L"Podaj nazwę lokalnego konta.\nTo jest plan konfiguracji; konto nie zostanie utworzone.",L"Plan: usuwanie zbędnych aplikacji, RAM, zasilanie,\nefekty wizualne, prywatność, Chrome.\nSilnik wykonawczy nie jest jeszcze dostępny.",L"Brak wykonanych operacji. To wersja testowa interfejsu.",L"Plan: OsamkaOS Control, historia zmian, tapeta i motyw.",L"Zakończono podgląd konfiguracji.\nNie zmieniono systemu ani plików ISO."};
void visible(HWND h,bool show){ShowWindow(h,show?SW_SHOW:SW_HIDE);}
void refresh(HWND w){
 visible(homeButton,page==1);visible(proButton,page==1);visible(updateButton,page==1);visible(infoButton,page==1);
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
 MoveWindow(homeButton,x,y,width/2-8,38,TRUE);
 MoveWindow(proButton,x+width/2,y,width/2-8,38,TRUE);
 MoveWindow(updateButton,x,y+50,width,38,TRUE);
 MoveWindow(infoButton,x,y+98,250,42,TRUE);
 MoveWindow(userBox,x,y,width,40,TRUE);
}
HWND child(HWND w,const wchar_t* cls,const wchar_t* name,DWORD style,int id){
 HWND h=CreateWindowExW(0,cls,name,WS_CHILD|WS_TABSTOP|style,0,0,0,0,w,reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),GetModuleHandleW(nullptr),nullptr);
 if(h)SendMessageW(h,WM_SETFONT,reinterpret_cast<WPARAM>(font),TRUE);return h;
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
  infoButton=child(w,L"BUTTON",L"Katalog Microsoft",BS_PUSHBUTTON,infoId);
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
  EndPaint(w,&ps);return 0;
 }
 case WM_COMMAND:if(HIWORD(wp)==BN_CLICKED){
  switch(LOWORD(wp)){
  case closeId:SendMessageW(w,WM_CLOSE,0,0);return 0;
  case backId:if(page>0)--page;refresh(w);return 0;
  case infoId:ShellExecuteW(w,L"open",L"https://catalog.update.microsoft.com/ScopedViewInline.aspx?updateid=a368a53d-af28-419a-ad82-bb5fa8017069",nullptr,nullptr,SW_SHOWNORMAL);return 0;
  case nextId:
   if(page==6){DestroyWindow(w);return 0;}
   if(page==1){pro=SendMessageW(proButton,BM_GETCHECK,0,0)==BST_CHECKED;updates=SendMessageW(updateButton,BM_GETCHECK,0,0)==BST_CHECKED;}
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
