"""Standalone JUCE-based host, no registration, no playback, no Windows audio changes."""
from pathlib import Path
import gc
import subprocess
import numpy as np
from pedalboard import load_plugin

root = Path(__file__).resolve().parents[2] / ".build" / "vst"
binary = root / "HaptiDeck.vst3/Contents/x86_64-win/HaptiDeck.vst3"

def check(hz):
    plugin = load_plugin(str(binary))
    n = hz // 100
    def process(a):
        return plugin.process(a, hz, buffer_size=n, reset=False)
    dry = np.full((2, n), 0.0625, dtype=np.float32)
    assert np.array_equal(dry, process(dry))
    with subprocess.Popen([str(root / "sender.exe"), str(hz)], stdout=subprocess.PIPE,
                          stdin=subprocess.PIPE, creationflags=subprocess.CREATE_NO_WINDOW) as tx:
        try:
            assert tx.stdout.read(1) == b"!", tx.poll()
            assert np.array_equal(dry, process(dry))
            changed = set()
            for j in range(2000):
                tx.stdin.write(b"+")
                tx.stdin.flush()
                raw = tx.stdout.read(16 * n)
                assert len(raw) == 16 * n, (j, tx.poll())
                a, expected = np.frombuffer(raw, dtype=np.float32).reshape(2, n, 2)
                got = process(a.T.copy())
                if not np.array_equal(got, expected.T):
                    raise AssertionError((hz, j, np.max(np.abs(got - expected.T))))
                if 15 <= j % 80 < 50 and not np.array_equal(got, a.T):
                    changed.add(j // 80)
            assert len(changed) == 25
            tx.stdin.write(b".")
            tx.stdin.flush()
            assert tx.wait(timeout=5) == 0
        finally:
            if tx.poll() is None:
                tx.kill()
    for _ in range(20):
        restored = process(dry)
    assert np.array_equal(dry, restored)
    print(f"{hz} Hz: 2000 reference blocks, 25 effects, 10 DualSense HID strikes + 10 queued taps, dry meters and disconnect bypass OK")

if __name__ == "__main__":
    for rate in (44100, 48000, 96000):
        check(rate)
        gc.collect()  # release the previous host instance before opening the next
