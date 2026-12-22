"""Convert the 31-byte packet payloads produced by KitPreview to a 45 kHz mono WAV."""
import ctypes as c
from pathlib import Path
import array, wave, math, os, subprocess
prefix=os.environ.get("OPUS_PREFIX") or subprocess.check_output(["brew","--prefix","opus"],text=True).strip()
lib=c.CDLL(str(Path(prefix)/"lib/libopus.dylib"))
lib.opus_decoder_create.restype=c.c_void_p
err=c.c_int()
decoder=c.c_void_p(lib.opus_decoder_create(48000,1,c.byref(err)))
assert decoder and err.value==0
data=Path(".build/percussion.opusblocks").read_bytes()
assert len(data)==6*56*62
pcm=array.array('h')
for i in range(0,len(data),31):
    block=(c.c_short*480)()
    assert lib.opus_decode(decoder,data[i:i+31],31,block,480,0)==480
    pcm.extend(block)
lib.opus_decoder_destroy(decoder)
for i in range(6):
    sound=pcm[i*56*960:(i+1)*56*960]
    peak=max(map(abs,sound))
    rms=math.sqrt(sum(x*x for x in sound)/len(sound))
    print(i+1,"peak",round(peak/32768,3),"RMS dBFS",round(20*math.log10(rms/32768),1))
    assert 500<peak<20000
with wave.open("Results/Drill-Kit.wav","wb") as output:
    output.setparams((1,2,45000,0,'NONE',''))
    output.writeframes(pcm.tobytes())
