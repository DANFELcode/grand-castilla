"""Generador de voces de personajes para Grand Castilla usando ElevenLabs API.

Uso:
  1. Crea un archivo `.env` en `grand-castilla/.env` (ignorado por Git) con:
       ELEVENLABS_API_KEY=sk_...
       STIVEN_VOICE_ID=TU_VOICE_ID_DE_ELEVENLABS
  2. Lista las voces disponibles en tu cuenta:
       python tools/generate_voices.py --list-voices
  3. Genera los dialogos del Capitulo 1:
       python tools/generate_voices.py
"""

import argparse
import json
import os
import sys
import urllib.error
import urllib.request

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
VOICES_DIR = os.path.join(PROJECT_ROOT, "assets", "audio", "voices")
ENV_PATH = os.path.join(PROJECT_ROOT, ".env")

API_BASE = "https://api.elevenlabs.io/v1"
DEFAULT_MODEL = "eleven_multilingual_v2"

# Lineas de dialogo por archivo -> (personaje, texto)
LINES = [
    (
        "stiven_c1_01.mp3",
        "stiven",
        "Otro mes más y la plata apenas alcanza... Entre el arriendo, la gasolina y los gastos de la moto, va a tocar trabajar bastante este mes.",
    ),
    (
        "stiven_c1_02.mp3",
        "stiven",
        "Si me atraso con el pago, ahí sí me meto en un problema serio.",
    ),
    (
        "stiven_c1_03.mp3",
        "stiven",
        "Bueno, justo salió un nuevo pedido en la aplicación, vamos a hacerlo de una vez.",
    ),
    (
        "m1_gotagota_01.mp3",
        "gotagota",
        "Buenas noches, Stiven. Menos mal llegó, ya nos íbamos a quedar esperándolo.",
    ),
    (
        "m1_stiven_01.mp3",
        "stiven",
        "Qué hubo... Apenas vengo de hacer dos pedidos, todavía no tengo la cuota completa.",
    ),
    (
        "m1_gotagota_02.mp3",
        "gotagota",
        "Con esos treinta mil de hoy apenas cubre los intereses. Mañana pasamos por el resto... y si no está la plata, nos llevamos la moto.",
    ),
    (
        "m1_stiven_02.mp3",
        "stiven",
        "Así no voy a salir de esta nunca... Si me quitan la moto, ahí sí me quedo sin con qué trabajar.",
    ),
]


def load_env(path: str) -> dict[str, str]:
    env: dict[str, str] = {}
    if os.path.exists(path):
        with open(path, "r", encoding="utf-8") as f:
            for raw in f:
                line = raw.strip()
                if not line or line.startswith("#") or "=" not in line:
                    continue
                k, v = line.split("=", 1)
                env[k.strip()] = v.strip().strip('"').strip("'")
    for k in ("ELEVENLABS_API_KEY", "STIVEN_VOICE_ID", "GOTAGOTA_VOICE_ID", "ELEVENLABS_MODEL"):
        if os.environ.get(k):
            env[k] = os.environ[k]
    return env


def api_request(endpoint: str, api_key: str, payload: dict | None = None) -> bytes:
    url = f"{API_BASE}{endpoint}"
    headers = {"xi-api-key": api_key}
    data = None
    if payload is not None:
        headers["Content-Type"] = "application/json"
        headers["Accept"] = "audio/mpeg"
        data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method="POST" if data else "GET")
    try:
        with urllib.request.urlopen(req, timeout=60) as resp:
            return resp.read()
    except urllib.error.HTTPError as e:
        body = e.read().decode("utf-8", errors="replace")
        print(f"Error HTTP {e.code} en {endpoint}:\n{body}", file=sys.stderr)
        sys.exit(1)


def list_voices(api_key: str) -> None:
    raw = api_request("/voices", api_key)
    data = json.loads(raw.decode("utf-8"))
    voices = data.get("voices", [])
    print(f"Voces en tu cuenta ({len(voices)}):\n")
    for v in voices:
        labels = v.get("labels") or {}
        accent = labels.get("accent", "")
        gender = labels.get("gender", "")
        age = labels.get("age", "")
        desc = ", ".join(x for x in (gender, age, accent) if x)
        print(f"  {v.get('voice_id')}  |  {v.get('name')}  ({desc})")


def estimate_mp3_duration_128kbps(path: str) -> float:
    # 128 kbps = 16000 bytes/sec
    return round(os.path.getsize(path) / 16000.0, 2)


def generate_all(api_key: str, voice_map: dict[str, str], model_id: str) -> None:
    os.makedirs(VOICES_DIR, exist_ok=True)
    for fname, character, text in LINES:
        voice_id = voice_map.get(character, "")
        if not voice_id:
            print(f"Falta VOICE_ID para '{character}'. Configura STIVEN_VOICE_ID en .env.", file=sys.stderr)
            sys.exit(1)
        payload = {
            "text": text,
            "model_id": model_id,
            "voice_settings": {
                "stability": 0.42,
                "similarity_boost": 0.78,
                "style": 0.30,
                "use_speaker_boost": True,
            },
        }
        audio_bytes = api_request(
            f"/text-to-speech/{voice_id}?output_format=mp3_44100_128",
            api_key,
            payload=payload,
        )
        out_path = os.path.join(VOICES_DIR, fname)
        with open(out_path, "wb") as f:
            f.write(audio_bytes)
        dur = estimate_mp3_duration_128kbps(out_path)
        print(f"Guardado {fname} ({len(audio_bytes)} bytes, ~{dur:.2f}s)")


def main() -> None:
    parser = argparse.ArgumentParser(description="Generar voces con ElevenLabs para Grand Castilla")
    parser.add_argument("--list-voices", action="store_true", help="Lista las voces disponibles en tu cuenta")
    args = parser.parse_args()

    env = load_env(ENV_PATH)
    api_key = env.get("ELEVENLABS_API_KEY", "")
    if not api_key:
        print(
            "Falta ELEVENLABS_API_KEY.\n"
            f"Crea {ENV_PATH} con:\n"
            "  ELEVENLABS_API_KEY=sk_...\n"
            "  STIVEN_VOICE_ID=...\n",
            file=sys.stderr,
        )
        sys.exit(1)

    if args.list_voices:
        list_voices(api_key)
        return

    voice_map = {
        "stiven": env.get("STIVEN_VOICE_ID", ""),
        "gotagota": env.get("GOTAGOTA_VOICE_ID", ""),
    }
    model_id = env.get("ELEVENLABS_MODEL", DEFAULT_MODEL)
    generate_all(api_key, voice_map, model_id)


if __name__ == "__main__":
    main()
