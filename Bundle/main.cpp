#include <windows.h>
#include <shlobj.h>
#include <sddl.h>
#include <objbase.h>
#include <filesystem>
#include <string>
#include <stdexcept>
#include "payload.h"
namespace fs=std::filesystem;
namespace {
void require(bool ok){if(!ok)throw std::runtime_error("Bundle extraction failed");}
bool regularDir(const fs::path& path){
 DWORD a=GetFileAttributesW(path.c_str());
 return a!=INVALID_FILE_ATTRIBUTES&&(a&FILE_ATTRIBUTE_DIRECTORY)&&!(a&FILE_ATTRIBUTE_REPARSE_POINT);
}
void writeResource(const Entry& e,const fs::path& target){
 HRSRC res=FindResourceW(nullptr,MAKEINTRESOURCEW(e.id),RT_RCDATA);
 require(res!=nullptr);
 DWORD bytes=SizeofResource(nullptr,res);require(bytes>0&&bytes<=4*1024*1024);
 HGLOBAL loaded=LoadResource(nullptr,res);require(loaded!=nullptr);
 const void* data=LockResource(loaded);require(data!=nullptr);
 std::error_code ec;
 fs::create_directories(target.parent_path(),ec);require(!ec&&regularDir(target.parent_path()));
 HANDLE h=CreateFileW(target.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
 require(h!=INVALID_HANDLE_VALUE);
 DWORD written=0;BOOL ok=WriteFile(h,data,bytes,&written,nullptr);BOOL flushed=FlushFileBuffers(h);CloseHandle(h);
 require(ok&&flushed&&written==bytes);
}
}
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int){
 if(MessageBoxW(nullptr,L"OsamkaOS Alpha — jeden plik instalatora.\nProgram wypakuje moduły do nowego chronionego katalogu Program Files i uruchomi konfigurator. Nie instaluje systemu automatycznie.\nKontynuować?",L"OsamkaOS",MB_YESNO|MB_ICONQUESTION|MB_DEFBUTTON2)!=IDYES)return 0;
 fs::path root;
 try {
  PWSTR programFiles=nullptr;require(SUCCEEDED(SHGetKnownFolderPath(FOLDERID_ProgramFiles,KF_FLAG_DEFAULT,nullptr,&programFiles)));
  fs::path parent(programFiles);CoTaskMemFree(programFiles);require(regularDir(parent));
  GUID guid{};require(SUCCEEDED(CoCreateGuid(&guid)));wchar_t id[40]{};require(StringFromGUID2(guid,id,40)>0);
  root=parent/(std::wstring(L"OsamkaOS-")+id);
  PSECURITY_DESCRIPTOR sd=nullptr;
  require(ConvertStringSecurityDescriptorToSecurityDescriptorW(L"O:BAG:BAD:P(A;OICI;FA;;;SY)(A;OICI;FA;;;BA)(A;OICI;GRGX;;;BU)",SDDL_REVISION_1,&sd,nullptr)!=FALSE);
  SECURITY_ATTRIBUTES sa{sizeof(sa),sd,FALSE};
  BOOL created=CreateDirectoryW(root.c_str(),&sa);LocalFree(sd);require(created!=FALSE);
  for(const auto& e:payload)writeResource(e,root/e.path);
  auto exe=root/L"OsamkaOS.exe";
  std::wstring cmd=L"\""+exe.wstring()+L"\"";
  STARTUPINFOW si{};si.cb=sizeof(si);PROCESS_INFORMATION pi{};
  require(CreateProcessW(exe.c_str(),cmd.data(),nullptr,nullptr,FALSE,0,nullptr,root.c_str(),&si,&pi)!=FALSE);
  CloseHandle(pi.hThread);CloseHandle(pi.hProcess);return 0;
 } catch(...) {
  auto msg=std::wstring(L"Nie udało się przygotować instalatora. Nie uruchomiono niekompletnego pakietu. Katalog roboczy: ")+root.wstring();
  MessageBoxW(nullptr,msg.c_str(),L"OsamkaOS",MB_OK|MB_ICONERROR);return 1;
 }
}
