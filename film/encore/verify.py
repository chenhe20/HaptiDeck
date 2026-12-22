"""Check both delivery files, frame counts and the transport-to-audio offset."""
from pathlib import Path
import subprocess,json
import numpy as np

root=Path('.build/encore')
source=root/'session/.build/show'
score=np.fromfile(source/'score.bin','<f4').reshape(1200,16)
anim=np.fromfile(source/'animation.bin','<f4').reshape(1200,128)
assert np.isfinite(anim).all()
assert np.array_equal(anim[:840,113],score[:840,0])
assert np.array_equal(anim[:840,80],score[:840,1])
assert np.array_equal(anim[:840,5],score[:840,3])
dry,wet=[np.fromfile(source/(s+'.f32'),'<f4').reshape(1200,1600) for s in ('input','output')]
for a,b in [(0,42),(138,187)]:
    np.testing.assert_allclose(dry[a:b],wet[a:b],atol=1e-4)
for a,b in [(54,110),(198,216),(288,460),(508,535),(602,636)]:
    assert np.any(np.abs(dry[a:b]-wet[a:b])>.001), (a,b)
reference=np.fromfile(source/'film.f32','<f4').reshape(-1,2)[:720000]
assert np.array_equal(reference[18*800:],wet[:882].reshape(-1,2))
for variant,size in [('9x16',(1080,1920)),('4K',(3840,2160))]:
    path=root/f'HaptiDeck-Encore-{variant}.mp4'
    info=json.loads(subprocess.check_output(['ffprobe','-v','error','-of','json','-show_streams',path]))
    v,a=info['streams']
    assert (v['width'],v['height'])==size and v['nb_frames']=='900' and v['r_frame_rate']=='60/1'
    assert all(float(track['duration'])==15 for track in (v,a))
    assert a['channels']==2 and a['sample_rate']=='48000'
    raw=subprocess.check_output(['ffmpeg','-v','error','-xerror','-i',path,'-map','0:a','-f','f32le','-','-map','0:v','-f','null','-'])
    sound=np.frombuffer(raw,'<f4').reshape(-1,2)[:720000]
    assert np.isfinite(sound).all() and np.max(abs(sound))<=1
    corr=np.corrcoef(sound.flatten(),reference.flatten())[0,1]
    print(variant,size,'900 frames / 15s, audio correlation',round(corr,5))
    assert corr>.985
