#include <windows.h>
#include <shellapi.h>
#include <commdlg.h>
#include <filesystem>
#include <cwchar>
#include <cwctype>
#include <string>
#include <array>
#include <algorithm>
#include <uxtheme.h>
#pragma comment(lib, "uxtheme.lib")
#include <objidl.h>
#include <gdiplus.h>
#include <d2d1.h>
#include <dwrite.h>
#include <wincodec.h>
#include <wrl/client.h>
#pragma comment(lib, "d2d1.lib")
#pragma comment(lib, "dwrite.lib")
#pragma comment(lib, "windowscodecs.lib")
#pragma comment(lib, "ole32.lib")
#include <memory>
#pragma comment(lib, "gdiplus.lib")
namespace {
constexpr COLORREF bg=RGB(9,11,25),fg=RGB(237,242,255),accent=RGB(57,198,255);
constexpr int nextId=101,backId=102,closeId=103,homeId=104,proId=105,updateId=106,userId=107,infoId=108,isoId=109,browseId=110,usbId=111,downloadId=112,usbHelpId=113,netId=114,inspectId=115,buildId=116,debloatId=117,xboxId=118,firstLogonId=119,controlId=120;
HWND nextButton,backButton,closeButton,homeButton,proButton,updateButton,userBox,infoButton,isoBox,browseButton,usbButton,downloadButton,usbHelpButton,netButton,inspectButton,buildButton,debloatButton,xboxButton,firstLogonButton,controlButton;
HFONT font,headline,smallFont;
HBRUSH brush;
std::unique_ptr<Gdiplus::Image> background;
ULONG_PTR gdipToken=0;
using Microsoft::WRL::ComPtr;
ComPtr<ID2D1Factory> d2dFactory;
ComPtr<IDWriteFactory> writeFactory;
ComPtr<ID2D1DCRenderTarget> renderTarget;
ComPtr<ID2D1SolidColorBrush> renderBrush;
ComPtr<IDWriteTextFormat> textNormal,textHeadline,textSmall;
ComPtr<IWICFormatConverter> imageSource;
ComPtr<ID2D1Bitmap> renderBitmap;
bool comReady=false;

constexpr UINT_PTR transitionTimer=17;
ULONGLONG transitionStart=0;

int page=0;
bool pro=false,updates=false;
std::wstring username,isoPath;
bool usb=false;
HANDLE deploymentProcess=nullptr;
constexpr UINT_PTR deploymentTimer=18;
DWORD deploymentExit=STILL_ACTIVE;
bool deploymentAttempted=false;
bool deploymentComplete=false;
int sidebarWidth=300, contentX=320, contentRight=900, controlsY=285, contentBottom=560;
int headingY=95,headingBottom=155,descriptionY=165;
int fontPx=20,smallPx=17,headlinePx=42;
const wchar_t* titles[]={L"Witaj w OsamkaOS",L"Wybierz system",L"Konto lokalne",L"Optymalizacja",L"Weryfikacja",L"Control i personalizacja",L"Zakończenie"};
const wchar_t* descriptions[]={L"Windows 10 22H2 | x64 | Gaming Edition\nWydajność. Minimalizm. Kontrola.",L"Wybierz oryginalny obraz ISO, edycję i aktualizacje.\nOpcja USB przygotuje pusty pendrive FAT32.",L"Podaj preferowaną nazwę konta lokalnego.\nNazwa zostanie przekazana do konfiguratora po OOBE. Hasło nie jest zapisywane.",L"Wybierz modyfikacje obrazu i konfigurator pierwszego logowania.\nRAM, CPU, zasilanie i prywatność skonfigurujesz po instalacji.",L"Stan budowania obrazu oraz przygotowania nośnika.",L"OsamkaOS Control: raporty, przywracanie i personalizacja.\nChrome, OneDrive, Edge, BitLocker oraz profil wydajności są dostępne w konfiguratorze po instalacji.",L"Przygotowanie zakończone. Oryginalny ISO zachowano.\nPoniżej podsumowanie i dalsze kroki."};
void releaseTarget(){renderBitmap.Reset();renderBrush.Reset();renderTarget.Reset();}
void releaseRenderer(){releaseTarget();imageSource.Reset();textSmall.Reset();textHeadline.Reset();textNormal.Reset();writeFactory.Reset();d2dFactory.Reset();}
void initializeRenderer(){
 if(!comReady)return;
 if(FAILED(D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED,d2dFactory.GetAddressOf())))return;
 if(FAILED(DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED,__uuidof(IDWriteFactory),reinterpret_cast<IUnknown**>(writeFactory.GetAddressOf()))))return;
 auto format=[](float size,DWRITE_FONT_WEIGHT weight,ComPtr<IDWriteTextFormat>& out){return writeFactory->CreateTextFormat(L"Segoe UI",nullptr,weight,DWRITE_FONT_STYLE_NORMAL,DWRITE_FONT_STRETCH_NORMAL,size,L"pl-PL",out.GetAddressOf());};
 if(FAILED(format(static_cast<float>(fontPx),DWRITE_FONT_WEIGHT_NORMAL,textNormal))||FAILED(format(static_cast<float>(headlinePx),DWRITE_FONT_WEIGHT_BOLD,textHeadline))||FAILED(format(static_cast<float>(smallPx),DWRITE_FONT_WEIGHT_NORMAL,textSmall))){releaseRenderer();return;}
}
bool ensureTarget(){
 if(!d2dFactory||!textNormal||!textHeadline||!textSmall)return false;
 if(renderTarget)return true;
 auto props=D2D1::RenderTargetProperties(D2D1_RENDER_TARGET_TYPE_DEFAULT,D2D1::PixelFormat(DXGI_FORMAT_B8G8R8A8_UNORM,D2D1_ALPHA_MODE_IGNORE),96,96);
 if(FAILED(d2dFactory->CreateDCRenderTarget(&props,renderTarget.GetAddressOf())))return false;
 if(FAILED(renderTarget->CreateSolidColorBrush(D2D1::ColorF(D2D1::ColorF::White),renderBrush.GetAddressOf()))){releaseTarget();return false;}
 if(imageSource&&FAILED(renderTarget->CreateBitmapFromWicBitmap(imageSource.Get(),nullptr,renderBitmap.GetAddressOf()))){releaseTarget();return false;}
 return true;
}
void loadBackground(){
 wchar_t exe[32768]{};DWORD len=GetModuleFileNameW(nullptr,exe,32768);
 if(!len||len>=32768||!gdipToken)return;
 auto file=std::filesystem::path(exe).parent_path()/L"Assets"/L"cs16-background.jpg";
 WIN32_FILE_ATTRIBUTE_DATA a{};
 if(!GetFileAttributesExW(file.c_str(),GetFileExInfoStandard,&a)||(a.dwFileAttributes&(FILE_ATTRIBUTE_DIRECTORY|FILE_ATTRIBUTE_REPARSE_POINT))||a.nFileSizeHigh||a.nFileSizeLow>2*1024*1024)return;
 auto img=std::make_unique<Gdiplus::Image>(file.c_str(),FALSE);
 if(img->GetLastStatus()!=Gdiplus::Ok||!img->GetWidth()||!img->GetHeight()||img->GetWidth()>4096||img->GetHeight()>4096)return;
 background=std::move(img);
 if(!comReady)return;
 ComPtr<IWICImagingFactory> factory;ComPtr<IWICBitmapDecoder> decoder;ComPtr<IWICBitmapFrameDecode> frame;ComPtr<IWICFormatConverter> converter;
 if(FAILED(CoCreateInstance(CLSID_WICImagingFactory,nullptr,CLSCTX_INPROC_SERVER,IID_PPV_ARGS(factory.GetAddressOf()))))return;
 if(FAILED(factory->CreateDecoderFromFilename(file.c_str(),nullptr,GENERIC_READ,WICDecodeMetadataCacheOnLoad,decoder.GetAddressOf())))return;
 if(FAILED(decoder->GetFrame(0,frame.GetAddressOf()))||FAILED(factory->CreateFormatConverter(converter.GetAddressOf())))return;
 if(SUCCEEDED(converter->Initialize(frame.Get(),GUID_WICPixelFormat32bppPBGRA,WICBitmapDitherTypeNone,nullptr,0,WICBitmapPaletteTypeCustom)))imageSource=std::move(converter);
}
void paintBackground(HDC dc,const RECT& r){
 FillRect(dc,&r,brush);
 if(!gdipToken)return;
 Gdiplus::Graphics g(dc);
 const int w=r.right,h=r.bottom;
 if(w<=0||h<=0)return;
 if(background){
  const double scale=std::max(static_cast<double>(w)/background->GetWidth(),static_cast<double>(h)/background->GetHeight());
  const int iw=static_cast<int>(background->GetWidth()*scale+0.5),ih=static_cast<int>(background->GetHeight()*scale+0.5);
  g.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
  g.DrawImage(background.get(),(w-iw)/2,(h-ih)/2,iw,ih);
 }
 Gdiplus::SolidBrush veil(Gdiplus::Color(72,5,9,22));g.FillRectangle(&veil,0,0,w,h);
 Gdiplus::SolidBrush sidebar(Gdiplus::Color(225,9,14,30));g.FillRectangle(&sidebar,0,0,sidebarWidth,h);
 Gdiplus::SolidBrush panel(Gdiplus::Color(page==0?145:225,9,14,30));g.FillRectangle(&panel,sidebarWidth,headingY-10,w-sidebarWidth-8,h-headingY-12);
 Gdiplus::SolidBrush line(Gdiplus::Color(255,57,198,255));g.FillRectangle(&line,0,0,sidebarWidth,4);
 const int track=w-contentX-20;g.FillRectangle(&line,contentX,h-16,track*(page+1)/7,3);
}
void startTransition(HWND w){BOOL enabled=TRUE;SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION,0,&enabled,0);if(!enabled)return;transitionStart=GetTickCount64();if(!SetTimer(w,transitionTimer,16,nullptr))transitionStart=0;}
void visible(HWND h,bool show){ShowWindow(h,show?SW_SHOW:SW_HIDE);}
void refresh(HWND w){
 visible(homeButton,page==1);visible(proButton,page==1);visible(updateButton,page==1);visible(infoButton,page==1);
 for(HWND h:{isoBox,browseButton,usbButton,downloadButton,netButton,inspectButton})visible(h,page==1);
 visible(usbHelpButton,false);visible(buildButton,false);
 for(HWND h:{debloatButton,xboxButton,firstLogonButton})visible(h,page==3);
 visible(controlButton,page==5);
 EnableWindow(xboxButton,SendMessageW(debloatButton,BM_GETCHECK,0,0)==BST_CHECKED);
 EnableWindow(downloadButton,SendMessageW(updateButton,BM_GETCHECK,0,0)==BST_CHECKED);
 EnableWindow(usbHelpButton,SendMessageW(usbButton,BM_GETCHECK,0,0)==BST_CHECKED);
 visible(userBox,page==2);EnableWindow(backButton,page>0&&!deploymentProcess&&!(page==4&&deploymentComplete));
 EnableWindow(closeButton,!deploymentProcess);
 EnableWindow(nextButton,!deploymentProcess&&(page!=4||deploymentComplete));
 SetWindowTextW(nextButton,page==6?L"Zamknij":page==0?L"Rozpocznij >":page==3?L"Buduj obraz >":L"Dalej >");
 InvalidateRect(w,nullptr,TRUE);
}
void geometry(HWND w){
 RECT r{};GetClientRect(w,&r);
 const int ww=static_cast<int>(r.right),hh=static_cast<int>(r.bottom);
 sidebarWidth=std::clamp(ww/3,180,360);
 contentX=sidebarWidth+16;contentRight=ww-20;
 headingY=hh<720?62:100;headingBottom=headingY+(hh<720?52:72);
 descriptionY=headingBottom+8;
 controlsY=std::max(descriptionY+76,hh*41/100);
 contentBottom=hh-82;
}
void layout(HWND w){
 RECT r{};GetClientRect(w,&r);
 geometry(w);
 int x=contentX,y=controlsY,width=std::max(1,contentRight-x);
 MoveWindow(closeButton,r.right-110,12,90,36,TRUE);
 MoveWindow(backButton,x,r.bottom-66,std::min(140,width/2-5),42,TRUE);
 MoveWindow(nextButton,contentRight-std::min(162,width/2-5),r.bottom-66,std::min(162,width/2-5),42,TRUE);
 int row=std::clamp((contentBottom-y-20)/5-4,24,40);
 const int actionWidth=std::min(145,width/4);
 MoveWindow(isoBox,x,y,width-2*actionWidth-12,row,TRUE);
 MoveWindow(browseButton,x+width-2*actionWidth-6,y,actionWidth,row,TRUE);
 MoveWindow(inspectButton,x+width-actionWidth,y,actionWidth,row,TRUE);
 MoveWindow(homeButton,x,y+row+4,width/2-8,row,TRUE);
 MoveWindow(proButton,x+width/2,y+row+4,width/2-8,row,TRUE);
 MoveWindow(updateButton,x,y+2*(row+4),width,row,TRUE);
 MoveWindow(infoButton,x,y+3*(row+4),width/3-6,row,TRUE);
 MoveWindow(downloadButton,x+width/3,y+3*(row+4),width/3-6,row,TRUE);
 MoveWindow(netButton,x+2*width/3,y+3*(row+4),width/3-6,row,TRUE);
 MoveWindow(usbButton,x,y+4*(row+4),width/2-8,row,TRUE);
 MoveWindow(usbHelpButton,x+width/2,y+4*(row+4),width/2-8,row,TRUE);
 MoveWindow(buildButton,x,y+5*(row+4),width,row,TRUE);
 MoveWindow(userBox,x,y,width,row,TRUE);
 MoveWindow(debloatButton,x,y,width,row,TRUE);
 MoveWindow(xboxButton,x,y+row+4,width,row,TRUE);
 MoveWindow(firstLogonButton,x,y+2*(row+4),width,row,TRUE);
 MoveWindow(controlButton,x,y,width,row,TRUE);
}
HWND child(HWND w,const wchar_t* cls,const wchar_t* name,DWORD style,int id){
 HWND h=CreateWindowExW(0,cls,name,WS_CHILD|WS_TABSTOP|style,0,0,0,0,w,reinterpret_cast<HMENU>(static_cast<INT_PTR>(id)),GetModuleHandleW(nullptr),nullptr);
 if(h){
  SendMessageW(h,WM_SETFONT,reinterpret_cast<WPARAM>(font),TRUE);
  // Standard themed checkbox/radio labels can be black on our dark background.
  if((style&BS_TYPEMASK)==BS_AUTOCHECKBOX||(style&BS_TYPEMASK)==BS_AUTORADIOBUTTON)SetWindowTheme(h,L"",L"");
 }
 return h;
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
void inspectIso(HWND w){
 if(!validIso()){MessageBoxW(w,L"Najpierw wybierz oryginalny plik ISO.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return;}
 wchar_t exe[32768]{};DWORD len=GetModuleFileNameW(nullptr,exe,32768);
 if(!len||len>=32768)return;
 auto script=std::filesystem::path(exe).parent_path()/L"USB"/L"Inspect-ISO.ps1";
 if(GetFileAttributesW(script.c_str())==INVALID_FILE_ATTRIBUTES){MessageBoxW(w,L"Brak modułu weryfikacji ISO. Rozpakuj całą paczkę.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return;}
 wchar_t sys[MAX_PATH]{};UINT n=GetSystemDirectoryW(sys,MAX_PATH);if(!n||n>=MAX_PATH)return;
 auto ps=std::filesystem::path(sys)/L"WindowsPowerShell"/L"v1.0"/L"powershell.exe";
 auto edition=SendMessageW(proButton,BM_GETCHECK,0,0)==BST_CHECKED?L"Pro":L"Home";
 auto args=L"-NoLogo -NoProfile -NoExit -File \""+script.wstring()+L"\" -SourceIso \""+isoPath+L"\" -Edition "+edition;
 if(reinterpret_cast<INT_PTR>(ShellExecuteW(w,L"runas",ps.c_str(),args.c_str(),nullptr,SW_SHOWNORMAL))<=32)MessageBoxW(w,L"Nie udało się uruchomić weryfikacji ISO.",L"OsamkaOS",MB_OK|MB_ICONWARNING);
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
bool startDeployment(HWND w,bool withUsb){
 if(!validIso()){MessageBoxW(w,L"Najpierw wybierz oryginalny plik ISO.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return false;}
 const bool updateSelected=SendMessageW(updateButton,BM_GETCHECK,0,0)==BST_CHECKED;
 const auto edition=SendMessageW(proButton,BM_GETCHECK,0,0)==BST_CHECKED?L"Pro":L"Home";
 std::wstring warning=std::wstring(L"Eksperymentalna budowa obrazu Windows 10 ")+edition+L".\nOryginalny ISO i bieżący system pozostaną nienaruszone.";
 if(updateSelected)warning+=L"\nAktualizacje: wymagany zaufany plan pakietów i uprawnienia ESU.";
 if(withUsb)warning+=L"\nPo udanej budowie: pusty pendrive FAT32 i osobne potwierdzenie kopiowania. Bez formatowania dysków.";
 warning+=L"\nKontynuować?";
 if(MessageBoxW(w,warning.c_str(),L"OsamkaOS / Budowa",MB_YESNO|MB_ICONWARNING|MB_DEFBUTTON2)!=IDYES)return false;
 wchar_t exe[32768]{};DWORD len=GetModuleFileNameW(nullptr,exe,32768);if(!len||len>=32768)return false;
 auto script=std::filesystem::path(exe).parent_path()/L"USB"/L"Start-Deployment.ps1";
 if(GetFileAttributesW(script.c_str())==INVALID_FILE_ATTRIBUTES){MessageBoxW(w,L"Brak modułu budowania. Rozpakuj całą paczkę.",L"OsamkaOS",MB_OK|MB_ICONERROR);return false;}
 wchar_t sys[MAX_PATH]{};UINT n=GetSystemDirectoryW(sys,MAX_PATH);if(!n||n>=MAX_PATH)return false;
 auto ps=std::filesystem::path(sys)/L"WindowsPowerShell"/L"v1.0"/L"powershell.exe";
 auto args=L"-NoLogo -NoProfile -File \""+script.wstring()+L"\" -SourceIso \""+isoPath+L"\" -Edition "+edition;
 if(updateSelected)args+=L" -WithUpdates";
 if(withUsb)args+=L" -PrepareUsb";
 args+=L" -WizardOptions";
 if(!username.empty()){
  constexpr wchar_t hex[]=L"0123456789ABCDEF";
  std::wstring encoded;
  for(wchar_t c:username){unsigned v=static_cast<unsigned>(c);for(unsigned shift:{0u,8u}){unsigned byte=(v>>shift)&255u;encoded+=hex[byte>>4];encoded+=hex[byte&15];}}
  args+=L" -AccountHex "+encoded;
 }
 if(SendMessageW(debloatButton,BM_GETCHECK,0,0)==BST_CHECKED){args+=L" -DebloatApps";if(SendMessageW(xboxButton,BM_GETCHECK,0,0)==BST_CHECKED)args+=L" -RemoveXboxApps";}
 if(SendMessageW(firstLogonButton,BM_GETCHECK,0,0)==BST_CHECKED)args+=L" -FirstLogon";
 SHELLEXECUTEINFOW launch{};launch.cbSize=sizeof(launch);launch.fMask=SEE_MASK_NOCLOSEPROCESS;launch.hwnd=w;launch.lpVerb=L"runas";launch.lpFile=ps.c_str();launch.lpParameters=args.c_str();launch.nShow=SW_SHOWNORMAL;
 if(!SetTimer(w,deploymentTimer,500,nullptr))return false;
 if(!ShellExecuteExW(&launch)||!launch.hProcess){KillTimer(w,deploymentTimer);MessageBoxW(w,L"Nie uruchomiono modułu budowania.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return false;}
 deploymentProcess=launch.hProcess;deploymentAttempted=true;deploymentComplete=false;deploymentExit=STILL_ACTIVE;return true;
}
bool validName(const std::wstring& s){
 if(s.empty()||s.size()>20||s.front()==L' '||s.back()==L' '||s==L"."||s==L".."||s.back()==L'.'||std::any_of(s.begin(),s.end(),[](wchar_t c){return c<32;}))return false;
 return s.find_first_of(L"\"/\\[]:;|=,+*?<>@")==std::wstring::npos&&s.find_first_not_of(L". ")!=std::wstring::npos;
}
void draw(HDC dc,RECT r,const wchar_t* s,HFONT f,COLORREF c){
 SelectObject(dc,f);SetTextColor(dc,c);SetBkMode(dc,TRANSPARENT);DrawTextW(dc,s,-1,&r,DT_LEFT|DT_WORDBREAK|DT_NOPREFIX);
}
LRESULT CALLBACK proc(HWND w,UINT m,WPARAM wp,LPARAM lp){
 switch(m){
 case WM_CREATE:{
  brush=CreateSolidBrush(bg);
  RECT client{};GetClientRect(w,&client);
  const bool compact=client.right<1100||client.bottom<720;
  fontPx=compact?16:20;smallPx=compact?14:17;headlinePx=compact?28:42;
  geometry(w);initializeRenderer();loadBackground();
  font=CreateFontW(-fontPx,0,0,0,FW_NORMAL,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  headline=CreateFontW(-headlinePx,0,0,0,FW_BOLD,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  smallFont=CreateFontW(-smallPx,0,0,0,FW_NORMAL,0,0,0,DEFAULT_CHARSET,0,0,CLEARTYPE_QUALITY,0,L"Segoe UI");
  nextButton=child(w,L"BUTTON",L"Dalej >",BS_OWNERDRAW,nextId);
  backButton=child(w,L"BUTTON",L"Wstecz",BS_OWNERDRAW,backId);
  closeButton=child(w,L"BUTTON",L"Anuluj",BS_OWNERDRAW,closeId);
  homeButton=child(w,L"BUTTON",L"Windows 10 Home",BS_AUTORADIOBUTTON|WS_GROUP,homeId);
  proButton=child(w,L"BUTTON",L"Windows 10 Pro",BS_AUTORADIOBUTTON,proId);
  updateButton=child(w,L"BUTTON",L"Integruj aktualizacje (wymaga planu ESU)",BS_AUTOCHECKBOX|WS_GROUP,updateId);
  userBox=child(w,L"EDIT",L"",WS_BORDER|ES_AUTOHSCROLL,userId);
  infoButton=child(w,L"BUTTON",L"Katalog LCU",BS_OWNERDRAW,infoId);
  isoBox=child(w,L"EDIT",L"Wybierz pobrany plik ISO",WS_BORDER|ES_READONLY|ES_AUTOHSCROLL,isoId);
  browseButton=child(w,L"BUTTON",L"Wybierz ISO...",BS_OWNERDRAW,browseId);
  inspectButton=child(w,L"BUTTON",L"Sprawdź ISO",BS_OWNERDRAW,inspectId);
  usbButton=child(w,L"BUTTON",L"Instalacja przez USB",BS_AUTOCHECKBOX,usbId);
  usbHelpButton=child(w,L"BUTTON",L"Buduj + USB",BS_OWNERDRAW,usbHelpId);
  buildButton=child(w,L"BUTTON",L"Buduj obraz WIM",BS_OWNERDRAW,buildId);
  downloadButton=child(w,L"BUTTON",L"Pobierz pakiety",BS_OWNERDRAW,downloadId);
  netButton=child(w,L"BUTTON",L"Pakiety .NET",BS_OWNERDRAW,netId);
  debloatButton=child(w,L"BUTTON",L"Usuń zbędne aplikacje Appx",BS_AUTOCHECKBOX,debloatId);
  xboxButton=child(w,L"BUTTON",L"Usuń aplikacje Xbox (opcjonalnie)",BS_AUTOCHECKBOX,xboxId);
  firstLogonButton=child(w,L"BUTTON",L"Optymalizacja po instalacji + Control",BS_AUTOCHECKBOX,firstLogonId);
  controlButton=child(w,L"BUTTON",L"Otwórz OsamkaOS Control",BS_OWNERDRAW,controlId);
  if(!debloatButton||!xboxButton||!firstLogonButton||!controlButton)return -1;
  SendMessageW(debloatButton,BM_SETCHECK,BST_CHECKED,0);
  SendMessageW(firstLogonButton,BM_SETCHECK,BST_CHECKED,0);
  if(!isoBox||!browseButton||!inspectButton||!buildButton||!usbButton||!usbHelpButton||!downloadButton||!netButton)return -1;
  if(!nextButton||!backButton||!closeButton||!homeButton||!proButton||!updateButton||!userBox||!infoButton)return -1;
  SendMessageW(homeButton,BM_SETCHECK,BST_CHECKED,0);
  SendMessageW(updateButton,BM_SETCHECK,BST_UNCHECKED,0);
  SendMessageW(usbButton,BM_SETCHECK,BST_CHECKED,0);
  SendMessageW(userBox,EM_SETLIMITTEXT,20,0);
  layout(w);refresh(w);return 0;
 }
 case WM_SIZE:if(nextButton)layout(w);return 0;
 case WM_CTLCOLORBTN:case WM_CTLCOLORSTATIC:{HDC dc=reinterpret_cast<HDC>(wp);SetTextColor(dc,fg);SetBkColor(dc,bg);return reinterpret_cast<LRESULT>(brush);}
 case WM_ERASEBKGND:return 1;
 case WM_TIMER:
 if(wp==deploymentTimer){
  if(deploymentProcess&&WaitForSingleObject(deploymentProcess,0)==WAIT_OBJECT_0){
   if(!GetExitCodeProcess(deploymentProcess,&deploymentExit))deploymentExit=1;
   CloseHandle(deploymentProcess);deploymentProcess=nullptr;KillTimer(w,deploymentTimer);
   deploymentComplete=deploymentExit==0;refresh(w);
  }return 0;
 }
 if(wp==transitionTimer){if(GetTickCount64()-transitionStart>=180){KillTimer(w,transitionTimer);transitionStart=0;}InvalidateRect(w,nullptr,FALSE);return 0;}break;
 case WM_DRAWITEM:{
  const auto* d=reinterpret_cast<const DRAWITEMSTRUCT*>(lp);if(!d||d->CtlType!=ODT_BUTTON)break;
  const bool primary=d->CtlID==nextId,disabled=(d->itemState&ODS_DISABLED)!=0,pressed=(d->itemState&ODS_SELECTED)!=0;
  COLORREF fill=disabled?RGB(28,36,52):primary?(pressed?RGB(21,123,195):RGB(13,100,174)):(pressed?RGB(38,60,83):RGB(20,33,51));
  HBRUSH b=CreateSolidBrush(fill);FillRect(d->hDC,&d->rcItem,b);DeleteObject(b);
  HBRUSH edge=CreateSolidBrush(primary?accent:RGB(56,76,103));FrameRect(d->hDC,&d->rcItem,edge);DeleteObject(edge);
  wchar_t label[128]{};GetWindowTextW(d->hwndItem,label,128);RECT rc=d->rcItem;
  auto old=SelectObject(d->hDC,font);SetBkMode(d->hDC,TRANSPARENT);SetTextColor(d->hDC,disabled?RGB(140,151,166):fg);DrawTextW(d->hDC,label,-1,&rc,DT_CENTER|DT_VCENTER|DT_SINGLELINE|DT_NOPREFIX);SelectObject(d->hDC,old);
  if(d->itemState&ODS_FOCUS){InflateRect(&rc,-4,-4);DrawFocusRect(d->hDC,&rc);}return TRUE;
 }
 case WM_PAINT:{
  PAINTSTRUCT ps{};HDC screen=BeginPaint(w,&ps);RECT r{};GetClientRect(w,&r);
  if(r.right<=0||r.bottom<=0){EndPaint(w,&ps);return 0;}
  HDC mem=CreateCompatibleDC(screen);HBITMAP bitmap=mem?CreateCompatibleBitmap(screen,r.right,r.bottom):nullptr;
  HGDIOBJ oldBitmap=bitmap?SelectObject(mem,bitmap):nullptr;HDC dc=bitmap?mem:screen;
  auto drawSceneText=[&](auto&& drawText){
  int x=contentX;
  drawText({12,16,sidebarWidth-8,68},L"OSAMKAOS",headline,accent);
  drawText({12,72,sidebarWidth-8,105},L"GAMING / SETUP ALPHA",smallFont,fg);
  const int step=std::max(38,std::min(54,(static_cast<int>(r.bottom)-130)/7));
  for(int i=0;i<7;++i){auto label=std::wstring(L"0")+std::to_wstring(i+1)+L"  "+titles[i];drawText({12,115+i*step,sidebarWidth-8,115+(i+1)*step},label.c_str(),smallFont,i==page?accent:(i<page?RGB(142,176,194):fg));}
  int offset=transitionStart?static_cast<int>(12*(180-std::min<ULONGLONG>(180,GetTickCount64()-transitionStart))/180):0;
  drawText({x+offset,headingY,contentRight,headingBottom},titles[page],headline,fg);
  drawText({x,descriptionY,contentRight,controlsY-6},descriptions[page],smallFont,fg);
  if(page==4){
   std::wstring state=deploymentProcess?L"Trwa przygotowanie. Szczegóły w oknie PowerShell.":deploymentComplete?L"Proces zakończony poprawnie. Rozruch i instalacja pozostają niezweryfikowane.":deploymentAttempted?L"Proces przerwany lub zakończony błędem. Kod: "+std::to_wstring(deploymentExit)+L". Wróć i sprawdź raporty.":L"Nie rozpoczęto budowania.";
   drawText({x,controlsY,contentRight,contentBottom},state.c_str(),font,accent);
  }
  if(page==6){
   auto plan=std::wstring(L"Windows 10 22H2 ")+(pro?L"Pro":L"Home")+L" x64\nKonto docelowe: "+username+L"\nAktualizacje: "+(updates?L"przekazano do integracji":L"bez integracji")+L"\n"+(usb?L"ESD-USB przygotowany. Uruchom komputer z USB w trybie UEFI.":L"Obraz WIM przygotowany. Utwórz nośnik przed instalacją.")+L"\nPo instalacji: konto, optymalizacja i Control.\nRozruch i końcowy stan Windows wymagają potwierdzenia.";
   drawText({x,controlsY,contentRight,contentBottom},plan.c_str(),smallFont,accent);
  }

  };
  bool drawn=false;
  if(ensureTarget()&&(!background||renderBitmap)&&SUCCEEDED(renderTarget->BindDC(dc,&r))){
   renderTarget->BeginDraw();renderTarget->Clear(D2D1::ColorF(9.0f/255,11.0f/255,25.0f/255));
   const float wpx=static_cast<float>(r.right),hpx=static_cast<float>(r.bottom);
   if(renderBitmap){auto size=renderBitmap->GetSize();const float k=std::max(wpx/size.width,hpx/size.height);const float iw=size.width*k,ih=size.height*k;renderTarget->DrawBitmap(renderBitmap.Get(),D2D1::RectF((wpx-iw)/2,(hpx-ih)/2,(wpx+iw)/2,(hpx+ih)/2));}
   auto fill=[](float l,float t,float rr,float b,D2D1_COLOR_F color){if(rr<=l||b<=t)return;renderBrush->SetColor(color);renderTarget->FillRectangle(D2D1::RectF(l,t,rr,b),renderBrush.Get());};
   fill(0,0,wpx,hpx,D2D1::ColorF(5.0f/255,9.0f/255,22.0f/255,72.0f/255));
   fill(0,0,static_cast<float>(sidebarWidth),hpx,D2D1::ColorF(9.0f/255,14.0f/255,30.0f/255,225.0f/255));
   fill(static_cast<float>(sidebarWidth),static_cast<float>(headingY-10),wpx-8,hpx-14,D2D1::ColorF(9.0f/255,14.0f/255,30.0f/255,page==0?145.0f/255:225.0f/255));
   fill(0,0,static_cast<float>(sidebarWidth),4,D2D1::ColorF(57.0f/255,198.0f/255,1.0f));
   fill(static_cast<float>(contentX),hpx-16,contentX+(wpx-contentX-20)*(page+1)/7,hpx-13,D2D1::ColorF(57.0f/255,198.0f/255,1.0f));
   drawSceneText([&](RECT rc,const wchar_t* value,HFONT fontHandle,COLORREF color){
    if(rc.right<=rc.left||rc.bottom<=rc.top)return;
    auto* fmt=fontHandle==headline?textHeadline.Get():fontHandle==smallFont?textSmall.Get():textNormal.Get();
    renderBrush->SetColor(D2D1::ColorF(GetRValue(color)/255.0f,GetGValue(color)/255.0f,GetBValue(color)/255.0f));
    renderTarget->DrawText(value,static_cast<UINT32>(wcslen(value)),fmt,D2D1::RectF(static_cast<float>(rc.left),static_cast<float>(rc.top),static_cast<float>(rc.right),static_cast<float>(rc.bottom)),renderBrush.Get(),D2D1_DRAW_TEXT_OPTIONS_CLIP);
   });
   drawn=SUCCEEDED(renderTarget->EndDraw());if(!drawn)releaseTarget();
  }
  if(!drawn){paintBackground(dc,r);drawSceneText([&](RECT rc,const wchar_t* value,HFONT fontHandle,COLORREF color){draw(dc,rc,value,fontHandle,color);});}
  if(bitmap){BitBlt(screen,0,0,r.right,r.bottom,mem,0,0,SRCCOPY);SelectObject(mem,oldBitmap);DeleteObject(bitmap);}
  if(mem)DeleteDC(mem);EndPaint(w,&ps);return 0;
 }
 case WM_COMMAND:if(HIWORD(wp)==BN_CLICKED){
  switch(LOWORD(wp)){
  case closeId:SendMessageW(w,WM_CLOSE,0,0);return 0;
  case backId:if(deploymentProcess||(page==4&&deploymentComplete))return 0;if(page>0){--page;startTransition(w);}refresh(w);return 0;
  case browseId:selectIso(w);return 0;
  case inspectId:inspectIso(w);return 0;
  case updateId:refresh(w);return 0;
  case downloadId:openUpdateDownloader(w);return 0;
  case netId:ShellExecuteW(w,L"open",L"https://www.catalog.update.microsoft.com/Search.aspx?q=KB5139773+22H2",nullptr,nullptr,SW_SHOWNORMAL);return 0;
  case usbId:refresh(w);return 0;
  case debloatId:if(SendMessageW(debloatButton,BM_GETCHECK,0,0)!=BST_CHECKED)SendMessageW(xboxButton,BM_SETCHECK,BST_UNCHECKED,0);refresh(w);return 0;
  case controlId:{
   wchar_t exe[32768]{};DWORD len=GetModuleFileNameW(nullptr,exe,32768);if(!len||len>=32768)return 0;
   auto control=std::filesystem::path(exe).parent_path()/L"OsamkaOSControl.exe";
   if(reinterpret_cast<INT_PTR>(ShellExecuteW(w,L"open",control.c_str(),nullptr,nullptr,SW_SHOWNORMAL))<=32)MessageBoxW(w,L"Brak aplikacji Control w paczce.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return 0;
  }
  case infoId:ShellExecuteW(w,L"open",L"https://catalog.update.microsoft.com/ScopedViewInline.aspx?updateid=a368a53d-af28-419a-ad82-bb5fa8017069",nullptr,nullptr,SW_SHOWNORMAL);return 0;
  case nextId:
   if(deploymentProcess)return 0;
   if(page==6){DestroyWindow(w);return 0;}
   if(page==1){if(!validIso()){MessageBoxW(w,L"Najpierw wybierz istniejący plik ISO. Pełna weryfikacja SHA-256 nastąpi przed budową obrazu.",L"OsamkaOS",MB_OK|MB_ICONWARNING);return 0;}usb=SendMessageW(usbButton,BM_GETCHECK,0,0)==BST_CHECKED;pro=SendMessageW(proButton,BM_GETCHECK,0,0)==BST_CHECKED;updates=SendMessageW(updateButton,BM_GETCHECK,0,0)==BST_CHECKED;}
   if(page==2){wchar_t name[21]{};GetWindowTextW(userBox,name,21);if(!validName(name)){MessageBoxW(w,L"Wprowadź poprawną nazwę konta (1–20 znaków).",L"OsamkaOS",MB_OK|MB_ICONWARNING);return 0;}username=name;}
   if(page==3&&!startDeployment(w,usb))return 0;
   if(page==4&&!deploymentComplete)return 0;
   ++page;startTransition(w);refresh(w);return 0;
  }
 }break;
 case WM_CLOSE:if(deploymentProcess)return 0;if(MessageBoxW(w,L"Zamknąć instalator?",L"OsamkaOS",MB_YESNO|MB_ICONQUESTION)==IDYES)DestroyWindow(w);return 0;
 case WM_DESTROY:KillTimer(w,deploymentTimer);if(deploymentProcess)CloseHandle(deploymentProcess);KillTimer(w,transitionTimer);releaseRenderer();background.reset();DeleteObject(font);DeleteObject(headline);DeleteObject(smallFont);DeleteObject(brush);PostQuitMessage(0);return 0;
 }
 return DefWindowProcW(w,m,wp,lp);
}
}
int WINAPI wWinMain(HINSTANCE instance,HINSTANCE,PWSTR,int){
 SetProcessDPIAware();
 const HRESULT comResult=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);comReady=SUCCEEDED(comResult)||comResult==RPC_E_CHANGED_MODE;
 Gdiplus::GdiplusStartupInput input;Gdiplus::GdiplusStartup(&gdipToken,&input,nullptr);
 struct Cleanup{HRESULT comResult;~Cleanup(){releaseRenderer();background.reset();if(gdipToken)Gdiplus::GdiplusShutdown(gdipToken);if(SUCCEEDED(comResult))CoUninitialize();}} cleanup{comResult};
 WNDCLASSW cls{};cls.hInstance=instance;cls.lpfnWndProc=proc;cls.hCursor=LoadCursorW(nullptr,IDC_ARROW);cls.hIcon=LoadIconW(instance,MAKEINTRESOURCEW(101));cls.lpszClassName=L"OsamkaOSV2";
 if(!RegisterClassW(&cls))return 1;
 POINT origin{0,0};MONITORINFO monitor{};monitor.cbSize=sizeof(monitor);if(!GetMonitorInfoW(MonitorFromPoint(origin,MONITOR_DEFAULTTOPRIMARY),&monitor))return 2;RECT work=monitor.rcMonitor;
 HWND w=CreateWindowExW(WS_EX_APPWINDOW,cls.lpszClassName,L"OsamkaOS Setup",WS_POPUP|WS_CLIPCHILDREN,work.left,work.top,work.right-work.left,work.bottom-work.top,nullptr,nullptr,instance,nullptr);
 if(!w)return 2;
 ShowWindow(w,SW_SHOW);UpdateWindow(w);MSG msg{};
 while(GetMessageW(&msg,nullptr,0,0)>0){if(!IsDialogMessageW(w,&msg)){TranslateMessage(&msg);DispatchMessageW(&msg);}}
 return 0;
}
