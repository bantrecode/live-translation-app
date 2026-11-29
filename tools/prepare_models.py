"""Builds the offline components that ship next to the exe (the `models/` folder).

    python tools/prepare_models.py                       # everything (translator, LLM, Whisper models)
    python tools/prepare_models.py --skip-llm            # smaller package, no local summaries
    python tools/prepare_models.py --whisper small distil-large-v3.5
    python tools/prepare_models.py --out D:/my_models

Output layout (same as the app's model folders):
    envit5/            VietAI/envit5-translation converted to CTranslate2 int8 (+ spiece.model)
    translator/        lt_translator.exe sidecar (PyInstaller, runs the envit5 model)
    llama/             llama.cpp llama-server.exe (CPU build)
    llm/               small instruct model in GGUF format (summaries / refinement offline)
    whisper-<name>/    sherpa-onnx Whisper models for speech recognition
    streaming-zipformer-en/  streaming recogniser for the live draft (instant words while speaking)

Every step is skipped when its output already exists, so it is safe to re-run.
Needs internet, ~5 GB of disk, and Python 3.10+ on PATH (virtual environments are created under tools/.venv-*).
"""
import argparse
import os
import shutil
import subprocess
import sys
import tarfile
import urllib.request
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent
LLAMA_URL = "https://github.com/ggml-org/llama.cpp/releases/download/b11756/llama-b11756-bin-win-cpu-x64.zip"
LLM_URL = "https://huggingface.co/Qwen/Qwen2.5-3B-Instruct-GGUF/resolve/main/qwen2.5-3b-instruct-q4_k_m.gguf"
WHISPER_URL = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/sherpa-onnx-whisper-{}.tar.bz2"
SPIECE_URL = "https://huggingface.co/VietAI/envit5-translation/resolve/main/spiece.model"


def download(url: str, dest: Path) -> None:
    print(f"  downloading {url}")
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(dest.suffix + ".part")
    urllib.request.urlretrieve(url, tmp)
    tmp.replace(dest)


def venv(name: str, packages: list[str]) -> Path:
    """Creates tools/.venv-<name> with [packages] once and returns its python."""
    env = ROOT / f".venv-{name}"
    py = env / ("Scripts/python.exe" if os.name == "nt" else "bin/python")
    if not py.exists():
        print(f"  creating virtual environment {env.name}")
        subprocess.run([sys.executable, "-m", "venv", str(env)], check=True)
        subprocess.run([str(py), "-m", "pip", "install", "-q", *packages], check=True)
    return py


def step_envit5(out: Path) -> None:
    dest = out / "envit5"
    if (dest / "model.bin").exists() and (dest / "spiece.model").exists():
        return print("envit5: already there")
    print("envit5: converting VietAI/envit5-translation (int8)")
    # ct2-transformers-converter needs transformers 4.x (5.x changed the tokenizer API)
    py = venv("convert", ["torch", "transformers<5", "sentencepiece", "ctranslate2", "protobuf"])
    converter = py.parent / ("ct2-transformers-converter.exe" if os.name == "nt" else "ct2-transformers-converter")
    subprocess.run([str(converter), "--model", "VietAI/envit5-translation", "--output_dir", str(dest),
                    "--quantization", "int8", "--force"], check=True)
    download(SPIECE_URL, dest / "spiece.model")


def step_translator(out: Path) -> None:
    dest = out / "translator"
    if (dest / "lt_translator.exe").exists():
        return print("translator: already there")
    print("translator: building lt_translator.exe")
    py = venv("build", ["-r", str(ROOT / "translator" / "requirements.txt")])
    work = ROOT / ".build-translator"
    subprocess.run([str(py), "-m", "PyInstaller", "--noconfirm", "--onedir", "--console", "--name", "lt_translator",
                    "--distpath", str(work / "dist"), "--workpath", str(work / "work"), "--specpath", str(work),
                    str(ROOT / "translator" / "lt_translator.py")], check=True)
    if dest.exists():
        shutil.rmtree(dest)
    shutil.copytree(work / "dist" / "lt_translator", dest)


def step_llama(out: Path) -> None:
    dest = out / "llama"
    if (dest / "llama-server.exe").exists():
        return print("llama.cpp: already there")
    print("llama.cpp: downloading llama-server")
    zpath = out / "llama.zip"
    download(LLAMA_URL, zpath)
    with zipfile.ZipFile(zpath) as z:
        z.extractall(dest)
    zpath.unlink()


def step_llm(out: Path) -> None:
    dest = out / "llm" / Path(LLM_URL).name
    if dest.exists():
        return print("llm: already there")
    print("llm: downloading Qwen2.5-3B-Instruct (Q4_K_M, ~2 GB)")
    download(LLM_URL, dest)


def step_whisper(out: Path, name: str) -> None:
    dest = out / f"whisper-{name}"
    if dest.exists() and any(dest.rglob("tokens.txt")):
        return print(f"whisper-{name}: already there")
    print(f"whisper-{name}: downloading")
    archive = out / f"whisper-{name}.tar.bz2"
    download(WHISPER_URL.format(name), archive)
    dest.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive, "r:bz2") as t:
        t.extractall(dest)
    archive.unlink()


STREAMING_URL = ("https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
                 "sherpa-onnx-streaming-zipformer-en-20M-2023-02-17.tar.bz2")


def step_streaming(out: Path) -> None:
    """Small streaming recogniser that shows words while the speaker is still talking (live draft)."""
    dest = out / "streaming-zipformer-en"
    if dest.exists() and any(dest.rglob("tokens.txt")):
        return print("streaming-zipformer-en: already there")
    print("streaming-zipformer-en: downloading")
    archive = out / "streaming-zipformer-en.tar.bz2"
    download(STREAMING_URL, archive)
    dest.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive, "r:bz2") as t:
        t.extractall(dest)
    archive.unlink()


def step_streaming_large(out: Path) -> None:
    """Larger, clearly more accurate streaming model (~310 MB) for the live draft."""
    dest = out / "streaming-zipformer-en-large"
    if dest.exists() and any(dest.rglob("tokens.txt")):
        return print("streaming-zipformer-en-large: already there")
    print("streaming-zipformer-en-large: downloading")
    archive = out / "streaming-zipformer-en-large.tar.bz2"
    download("https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
             "sherpa-onnx-streaming-zipformer-en-2023-06-26.tar.bz2", archive)
    dest.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive, "r:bz2") as t:
        t.extractall(dest)
    archive.unlink()


def step_speaker(out: Path) -> None:
    """Voice-embedding model (~26 MB) used to tell apart 2-4 speakers."""
    dest = out / "speaker-embedding"
    dest.mkdir(parents=True, exist_ok=True)
    f = dest / "wespeaker_en_voxceleb_resnet34.onnx"
    if f.exists() and f.stat().st_size > 1_000_000:
        return print("speaker-embedding: already there")
    print("speaker-embedding: downloading")
    download("https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/"
             "wespeaker_en_voxceleb_resnet34.onnx", f)


def step_vietnamese(out: Path) -> None:
    """Fast Vietnamese recogniser (zipformer transducer, ~60 MB, ~50 ms per sentence vs ~1.5 s for Whisper small)."""
    dest = out / "vi-zipformer"
    if dest.exists() and any(dest.rglob("tokens.txt")):
        return print("vi-zipformer: already there")
    print("vi-zipformer: downloading")
    archive = out / "vi-zipformer.tar.bz2"
    download("https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/"
             "sherpa-onnx-zipformer-vi-int8-2025-04-20.tar.bz2", archive)
    dest.mkdir(parents=True, exist_ok=True)
    with tarfile.open(archive, "r:bz2") as t:
        t.extractall(dest)
    archive.unlink()


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default=str(ROOT.parent / "offline_models"), help="output folder (default: offline_models/)")
    ap.add_argument("--skip-llm", action="store_true", help="do not include the local LLM (saves ~2 GB)")
    ap.add_argument("--skip-translator", action="store_true", help="do not include the offline translator")
    ap.add_argument("--whisper", nargs="*", default=["distil-large-v3.5", "small"],
                    help="Whisper models to include (default: distil-large-v3.5 small; pass none to skip)")
    args = ap.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    if not args.skip_translator:
        step_envit5(out)
        step_translator(out)
    if not args.skip_llm:
        step_llama(out)
        step_llm(out)
    for name in args.whisper or []:
        step_whisper(out, name)
    step_streaming(out)
    step_streaming_large(out)
    step_speaker(out)
    step_vietnamese(out)
    step_whisper(out, "tiny")  # language identification for face-to-face mode
    print(f"\nDone. Offline models are in {out}")


if __name__ == "__main__":
    main()
