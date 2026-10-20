"""Offline EN<->VI translator sidecar for Live Translation.

Runs VietAI/envit5-translation (converted to CTranslate2 int8) and talks to the app over stdin/stdout:

  request : {"id": 1, "dir": "en2vi" | "vi2en", "text": "..."}
  response: {"id": 1, "text": "..."}   or   {"id": 1, "error": "..."}

It prints {"ready": true} once the model is loaded. Usage: lt_translator --model <dir>
The model dir holds model.bin, shared_vocabulary.json and spiece.model.
"""
import argparse
import json
import os
import sys

import ctranslate2
import sentencepiece as spm


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--model", required=True)
    ap.add_argument("--threads", type=int, default=max(2, (os.cpu_count() or 4) // 2))
    args = ap.parse_args()

    sp = spm.SentencePieceProcessor(model_file=os.path.join(args.model, "spiece.model"))
    translator = ctranslate2.Translator(args.model, device="cpu", compute_type="int8", intra_threads=args.threads)

    def translate(text: str, direction: str) -> str:
        prefix = "en: " if direction == "en2vi" else "vi: "
        tokens = sp.encode(prefix + text, out_type=str) + ["</s>"]
        result = translator.translate_batch([tokens], beam_size=4, max_decoding_length=256)
        out = sp.decode(result[0].hypotheses[0]).strip()
        # the model answers with the target-language prefix ("vi: ..." / "en: ...")
        return out[3:].strip() if out[:3] in ("vi:", "en:") else out

    out = sys.stdout
    out.reconfigure(encoding="utf-8")
    sys.stdin.reconfigure(encoding="utf-8")
    out.write(json.dumps({"ready": True}) + "\n")
    out.flush()

    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
            reply = {"id": req.get("id"), "text": translate(req["text"], req["dir"])}
        except Exception as e:  # keep serving after a bad request
            reply = {"id": None, "error": str(e)}
            try:
                reply["id"] = json.loads(line).get("id")
            except Exception:
                pass
        out.write(json.dumps(reply, ensure_ascii=False) + "\n")
        out.flush()


if __name__ == "__main__":
    main()
