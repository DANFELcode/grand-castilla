import asyncio
import os
import edge_tts

PROJECT_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
VOICES_DIR = os.path.join(PROJECT_ROOT, "assets", "audio", "voices")

# Voz masculina colombiana natural (Microsoft Neural es-CO) con cadencia tranquila de joven de 27 años.
STIVEN_VOICE = "es-CO-GonzaloNeural"
STIVEN_RATE = "-4%"
STIVEN_PITCH = "-2Hz"

LINES = [
    (
        "stiven_c1_01.mp3",
        STIVEN_VOICE,
        STIVEN_RATE,
        STIVEN_PITCH,
        "Otro mes más y la plata apenas alcanza... Entre el arriendo, la gasolina y los gastos de la moto, va a tocar trabajar bastante este mes.",
    ),
    (
        "stiven_c1_02.mp3",
        STIVEN_VOICE,
        STIVEN_RATE,
        STIVEN_PITCH,
        "Si me atraso con el pago, ahí sí me meto en un problema serio.",
    ),
    (
        "stiven_c1_03.mp3",
        STIVEN_VOICE,
        STIVEN_RATE,
        STIVEN_PITCH,
        "Mira, justo salió un nuevo pedido en la aplicación. Bueno... vamos a hacerlo de una vez.",
    ),
]


def estimate_mp3_duration_48kbps(path: str) -> float:
    # edge-tts outputs 24kHz 48kbps mono MP3 (6000 bytes/sec).
    size = os.path.getsize(path)
    return round(size / 6000.0, 2)


async def generate_all() -> None:
    os.makedirs(VOICES_DIR, exist_ok=True)
    for fname, voice, rate, pitch, text in LINES:
        out_path = os.path.join(VOICES_DIR, fname)
        comm = edge_tts.Communicate(text=text, voice=voice, rate=rate, pitch=pitch)
        await comm.save(out_path)
        dur = estimate_mp3_duration_48kbps(out_path)
        print(f"Saved {fname} ({os.path.getsize(out_path)} bytes, ~{dur:.2f}s)")


if __name__ == "__main__":
    asyncio.run(generate_all())
