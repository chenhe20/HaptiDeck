#pragma once
#include <SDL3/SDL.h>
#define DR_MP3_IMPLEMENTATION
#include "../third_party/dr_libs/dr_mp3.h"
#define DR_FLAC_IMPLEMENTATION
#include "../third_party/dr_libs/dr_flac.h"

// Decode incrementally into the same stereo 48 kHz bus used for performance.
// This converter never attaches to a playback device. Only Track's post-DSP
// stream is audible, including during a loop or an effect transition.
struct AudioFile {
  drmp3 mp3{};
  drflac *flac=nullptr;
  bool mpeg=false;
  int channels=0;
  SDL_AudioStream *converter=nullptr;
  void close() {
    if (mpeg) drmp3_uninit(&mp3);
    if (flac) drflac_close(flac);
    if (converter) SDL_DestroyAudioStream(converter);
    mpeg=false; flac=nullptr; converter=nullptr;
  }
  ~AudioFile(){ close(); }
  bool open(const wchar_t *path) {
    close();
    const wchar_t* ext=wcsrchr(path,L'.');
    if (!ext) return false;
    int rate=0;
    if (!_wcsicmp(ext,L".mp3")) {
      mpeg=drmp3_init_file_w(&mp3,path,nullptr)!=0;
      if (!mpeg) return false;
      channels=mp3.channels; rate=mp3.sampleRate;
    } else if (!_wcsicmp(ext,L".flac")) {
      flac=drflac_open_file_w(path,nullptr);
      if (!flac) return false;
      channels=flac->channels; rate=flac->sampleRate;
    }
    if (rate<8000 || rate>192000 || channels<1 || channels>8) {close();return false;}
    SDL_AudioSpec from{SDL_AUDIO_F32,channels,rate},to{SDL_AUDIO_F32,2,48000};
    converter=SDL_CreateAudioStream(&from,&to);
    if (!converter) {close();return false;}
    return true;
  }
  bool read(float *dst,int frames) {
    float samples[1024*8];
    int bytes=frames*8;
    bool rewound=false;
    while (SDL_GetAudioStreamAvailable(converter)<bytes) {
      int n=int(mpeg ? drmp3_read_pcm_frames_f32(&mp3,1024,samples) :
                       drflac_read_pcm_frames_f32(flac,1024,samples));
      if (n==0) {
        if (rewound || !(mpeg ? drmp3_seek_to_pcm_frame(&mp3,0) :
                               drflac_seek_to_pcm_frame(flac,0))) return false;
        rewound=true;
      } else {
        rewound=false;
        if (!SDL_PutAudioStreamData(converter,samples,n*channels*sizeof(float))) return false;
      }
    }
    return SDL_GetAudioStreamData(converter,dst,bytes)==bytes;
  }
};
