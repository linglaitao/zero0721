"""Check samples captured at the output of the real Suika2 audio callback."""
from pathlib import Path
import array
import json
import sys
import wave

base = Path(sys.argv[1])
stats = json.loads(base.with_suffix(".json").read_bytes())
with wave.open(str(base.with_suffix(".wav")), "rb") as audio:
    assert (audio.getnchannels(), audio.getframerate(), audio.getsampwidth()) == (2, 44100, 2)
    pcm = array.array("h", audio.readframes(audio.getnframes()))
peak = max(map(abs, pcm), default=0)
print("Suika2", stats, "WAV frames", len(pcm)//2, "peak", peak)
assert stats["pcm"] > 1000 and peak > 128, "silent output"
assert stats["blend"] > 0 and stats["saved"] and stats["loaded"], "transition or save failed"
assert (stats["width"],stats["height"]) == (1600,900)
