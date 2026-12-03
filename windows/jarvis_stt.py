"""Speech-to-text worker for the Jarvis helper.

The helper starts this file with the Python of the owner's Gujarati dictation
project (D:\\GUJU), because that Python already has the speech libraries. It
loads two models once and then answers requests until its input closes:

    Gujarati, Hindi   AI4Bharat IndicConformer 600M, through D:\\GUJU's voice_core
    English           NVIDIA Parakeet TDT 0.6B v3 (the model Hey Nixi uses)

Usage:  python jarvis_stt.py <GUJU folder> <Parakeet folder>

Talks over stdin/stdout. One JSON line is written when the models are loaded:
    {"ready": true, "langs": ["gu", "hi", "en"], "errors": {...}}
Each request is one JSON line followed by that many bytes of 16 kHz mono
signed 16-bit audio, and gets one JSON line back:
    {"lang": "gu", "bytes": 64000}  ->  {"text": "...", "seconds": 0.21}
"""
import json
import os
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
SAMPLE_RATE = 16000
INDIC_LANGS = ("gu", "hi")


def log(*parts):
    print(*parts, file=sys.stderr, flush=True)


class Engines:
    def __init__(self, guju, parakeet):
        self.guju = Path(guju)
        self.parakeet = Path(parakeet)
        self.indic = None
        self.english = None
        self.errors = {}

    def load(self):
        try:
            # The Gujarati project keeps its models in its own folder and must
            # not go looking for them on the internet.
            os.environ.setdefault("HF_HUB_CACHE", str(self.guju / "models" / "huggingface"))
            os.environ.setdefault("HF_HUB_OFFLINE", "1")
            sys.path.insert(0, str(self.guju / "server"))
            import voice_core

            voice_core._add_cuda_dlls()
            core = voice_core.VoiceCore()
            core._load_indic(log)  # only the speech model, not Whisper or Qwen
            if core.indic is None:
                raise RuntimeError(core.errors.get("indic", "did not load"))
            self.indic = core
        except Exception as error:  # noqa: BLE001
            self.errors["indic"] = str(error)
            log("Gujarati/Hindi model is off:", error)
        try:
            sys.path.insert(0, str(HERE / "stt_libs"))
            import onnx_asr

            self.english = onnx_asr.load_model(
                "nemo-parakeet-tdt-0.6b-v3", str(self.parakeet), quantization="int8",
                providers=["CPUExecutionProvider"])
        except Exception as error:  # noqa: BLE001
            self.errors["english"] = str(error)
            log("English model is off:", error)

    def langs(self):
        found = list(INDIC_LANGS) if self.indic else []
        return found + (["en"] if self.english else [])

    def transcribe(self, audio, lang):
        if lang in INDIC_LANGS and self.indic:
            return self.indic._run_indic(audio, lang)
        if lang == "en" and self.english:
            return str(self.english.recognize(audio, sample_rate=SAMPLE_RATE)).strip()
        raise RuntimeError(f"no speech model for language {lang!r}")


def main():
    import numpy as np

    # Libraries print progress to stdout; keep the real stdout for answers only.
    answers = sys.stdout.buffer
    sys.stdout = sys.stderr
    requests = sys.stdin.buffer

    def answer(message):
        answers.write(json.dumps(message, ensure_ascii=False).encode("utf-8") + b"\n")
        answers.flush()

    engines = Engines(sys.argv[1], sys.argv[2])
    engines.load()
    answer({"ready": True, "langs": engines.langs(), "errors": engines.errors})

    while True:
        line = requests.readline()
        if not line:
            return
        try:
            request = json.loads(line)
            pcm = requests.read(int(request["bytes"]))
            audio = np.frombuffer(pcm, dtype="<i2").astype(np.float32) / 32768.0
            started = time.perf_counter()
            text = engines.transcribe(audio, request.get("lang", "gu")) if len(audio) else ""
            answer({"text": text, "seconds": round(time.perf_counter() - started, 2)})
        except Exception as error:  # noqa: BLE001
            answer({"error": str(error)})


if __name__ == "__main__":
    main()
