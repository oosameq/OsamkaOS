#include <windows.h>
#include <shlobj.h>
#include <sddl.h>
#include <objbase.h>
#include <filesystem>
#include <string>
#include <stdexcept>
#include <bcrypt.h>
#include <vector>
#include <cwchar>
#include <utility>
#pragma comment(lib, "bcrypt.lib")
#include "payload.h"
namespace fs=std::filesystem;
namespace {
void require(bool ok){if(!ok)throw std::runtime_error("Bundle extraction failed");}
bool regularDir(const fs::path& path){
 DWORD a=GetFileAttributesW(path.c_str());
 return a!=INVALID_FILE_ATTRIBUTES&&(a&FILE_ATTRIBUTE_DIRECTORY)&&!(a&FILE_ATTRIBUTE_REPARSE_POINT);
}
std::wstring sha256(const void* data,DWORD bytes){
 BCRYPT_ALG_HANDLE alg=nullptr;
 require(BCryptOpenAlgorithmProvider(&alg,BCRYPT_SHA256_ALGORITHM,nullptr,0)>=0);
 struct Guard {BCRYPT_ALG_HANDLE alg;~Guard(){BCryptCloseAlgorithmProvider(alg,0);}} guard{alg};
 unsigned char digest[32]{};
 require(BCryptHash(alg,nullptr,0,reinterpret_cast<PUCHAR>(const_cast<void*>(data)),bytes,digest,sizeof(digest))>=0);
 constexpr wchar_t hex[]=L"0123456789ABCDEF";
 std::wstring result;result.reserve(64);
 for(unsigned char v:digest){result+=hex[v>>4];result+=hex[v&15];}
 return result;
}
std::pair<const void*,DWORD> resourceData(const Entry& e){
 HRSRC res=FindResourceW(nullptr,MAKEINTRESOURCEW(e.id),RT_RCDATA);
 require(res!=nullptr);
 DWORD bytes=SizeofResource(nullptr,res);require(bytes>0&&bytes<=4*1024*1024);
 HGLOBAL loaded=LoadResource(nullptr,res);require(loaded!=nullptr);
 const void* data=LockResource(loaded);require(data!=nullptr);require(sha256(data,bytes)==e.sha256);
 return {data,bytes};
}
void writeResource(const Entry& e,const fs::path& target){
 const auto [data,bytes]=resourceData(e);
 std::error_code ec;
 fs::create_directories(target.parent_path(),ec);require(!ec&&regularDir(target.parent_path()));
 HANDLE h=CreateFileW(target.c_str(),GENERIC_WRITE,0,nullptr,CREATE_NEW,FILE_ATTRIBUTE_NORMAL,nullptr);
 require(h!=INVALID_HANDLE_VALUE);
 DWORD written=0;BOOL ok=WriteFile(h,data,bytes,&written,nullptr);BOOL flushed=FlushFileBuffers(h);CloseHandle(h);
 require(ok&&flushed&&written==bytes);
 h=CreateFileW(target.c_str(),GENERIC_READ,FILE_SHARE_READ,nullptr,OPEN_EXISTING,FILE_FLAG_OPEN_REPARSE_POINT,nullptr);
 require(h!=INVALID_HANDLE_VALUE);
 std::vector<unsigned char> check(bytes);
 DWORD read=0;LARGE_INTEGER size{};BOOL sized=GetFileSizeEx(h,&size);ok=ReadFile(h,check.data(),bytes,&read,nullptr);CloseHandle(h);
 require(sized&&size.QuadPart==bytes&&ok&&read==bytes&&sha256(check.data(),bytes)==e.sha256);
}
}
int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR args,int){
 // CI integrity check: no extraction, no setup launch, no disk modifications.
 if(args&&std::wcscmp(args,L"/verify-payload")==0){
  try{for(const auto& e:payload)(void)resourceData(e);return 0;}catch(...){return 1;}
 }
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
