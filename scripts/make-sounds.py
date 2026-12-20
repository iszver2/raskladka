#!/usr/bin/env python3
"""Собирает собственные звуки программы: два коротких двухнотных сигнала.

    python3 scripts/make-sounds.py     # пишет Resources/Sounds/*.wav

to-first.wav  — перевод в первую раскладку пары (латиница): ноты вверх.
to-second.wav — перевод во вторую раскладку пары (кириллица): ноты вниз.
auto.wav      — автоисправление без смены раскладки: одна тихая нота.
Только стандартная библиотека; звуки свои, чужих записей нет.
"""
import math
import pathlib
import struct
import wave

RATE = 44100
PEAK = 0.28          # тихо: это отклик на нажатие, а не предупреждение
LOW, HIGH = 784.0, 1174.7   # соль и ре второй-третьей октавы


def note(freq: float, seconds: float) -> list[float]:
    count = int(RATE * seconds)
    attack = int(RATE * 0.004)
    tau = seconds / 3.0
    samples = []
    for i in range(count):
        t = i / RATE
        envelope = min(1.0, i / attack) * math.exp(-t / tau)
        wave_value = math.sin(2 * math.pi * freq * t) + 0.22 * math.sin(4 * math.pi * freq * t)
        samples.append(PEAK * envelope * wave_value / 1.22)
    return samples


def write(path: pathlib.Path, samples: list[float]) -> None:
    samples = samples + [0.0] * int(RATE * 0.01)
    with wave.open(str(path), "wb") as out:
        out.setnchannels(1)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(b"".join(struct.pack("<h", int(max(-1.0, min(1.0, s)) * 32767)) for s in samples))


def main() -> None:
    target = pathlib.Path(__file__).resolve().parent.parent / "Resources" / "Sounds"
    target.mkdir(parents=True, exist_ok=True)
    write(target / "to-first.wav", note(LOW, 0.055) + note(HIGH, 0.085))
    write(target / "to-second.wav", note(HIGH, 0.055) + note(LOW, 0.085))
    # Автоисправление (ёфикация, опечатка): одна тихая короткая нота — заметить, но не отвлечься.
    write(target / "auto.wav", [0.7 * s for s in note(988.0, 0.06)])
    for name in ("to-first.wav", "to-second.wav", "auto.wav"):
        print(name, (target / name).stat().st_size, "байт")


if __name__ == "__main__":
    main()
