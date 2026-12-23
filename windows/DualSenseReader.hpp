#pragma once
#include "PadInput.hpp"
#include <SDL3/SDL.h>
#include <SDL3/SDL_hidapi.h>
#include <atomic>
#include <mutex>
#include <thread>

// Keep reading while WebView resizes, WASAPI reopens or a Bluetooth write
// blocks. Only the reader touches this HID handle until the thread joins.
class DualSenseReader {
  struct Report {
    std::array<Uint8,128> bytes;
    int length;
    Uint64 at;
  };
  std::array<Report,128> fifo{};
  unsigned head=0,tail=0;
  std::mutex gate;
  std::thread reader;
  SDL_hid_device* handle=nullptr;
  std::atomic<bool> stopping{false},failed{false};
  void receive(){
    while(!stopping){
      Report report{};
      report.length=SDL_hid_read_timeout(handle,report.bytes.data(),report.bytes.size(),10);
      if(report.length<0){failed=true;return;}
      if(!report.length)continue;
      report.at=SDL_GetTicks();
      std::lock_guard lock(gate);
      if(head-tail==fifo.size())++tail;
      fifo[head++%fifo.size()]=report;
    }
  }
public:
  explicit operator bool() const {return handle!=nullptr;}
  ~DualSenseReader(){close();}
  void close(){
    stopping=true;
    if(reader.joinable())reader.join();
    if(handle)SDL_hid_close(handle);
    handle=nullptr;head=tail=0;
  }
  void open(const char* path){
    close();
    handle=SDL_hid_open_path(path);
    if(!handle)return;
    failed=false;stopping=false;
    try{reader=std::thread([this]{receive();});}
    catch(...){close();}
  }
  int drain(PadInput& raw){
    if(failed){close();return -1;}
    std::lock_guard lock(gate);
    int count=0;
    auto now=SDL_GetTicks();
    while(tail!=head){
      auto& report=fifo[tail++%fifo.size()];
      if(now-report.at<=160 && raw.read(report.bytes.data(),report.length,report.at))++count;
    }
    return count;
  }
};
