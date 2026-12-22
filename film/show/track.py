"""Add a harmonically bright melodic line to the original score for the DJ passage."""
import sys
sys.path.insert(0,'film')
from score import score, np, sr, beat, pi
x=score(True,live=True)
for bar,root in enumerate([0,0,3,-2,0,7,3,-2,0,0,-5]):
    for i,(at,n) in enumerate([(0,12),(.75,19),(1.5,27),(2,24),(2.5,19),(3.25,15)]):
        t=np.arange(18600)/sr
        p=2*pi*184.997*2**((n+root)/12)*t
        a=np.minimum(1,t*360)*np.exp(-10*t)
        pluck=a*(np.sin(p+2.3*a*np.sin(2*p))+.5*np.sin(p*1.5)+.25*np.sin(p*4))
        for j in range(3):
            start=int((4*bar+at+.75*j)*beat)
            x[start:start+len(t)]+=pluck[:,None]*np.sqrt([1.42,.58][::(-1)**(i+j)])*.164*(.40**j)*(.34 if bar<4 else 1)
np.ascontiguousarray(.91*np.tanh(1.25*x),dtype='<f4').tofile('.build/show/input.f32')
