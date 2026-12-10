#!/usr/bin/env python3
"""Готовит тихий поток для keepalive Bluetooth-колонки.

Пишет WAV с фильтрованным шумом на уровне около -50 dBFS (пик около -36 dBFS).
Такой сигнал не слышно в комнате, но это не цифровая тишина: колонки LG и
подобные считают его входным сигналом и не запускают таймер «нет сигнала»,
поэтому не выключаются через 10–20 минут простоя.

Использование: python3 generate-wav.py <путь.wav>
"""
import math
import os
import struct
import sys
import wave

RATE = 48000
CHANNELS = 2
RMS_DBFS = -50.0


def smooth_noise(seconds):
    """Шум с преобладанием низких частот: без «шипения» и без тона, который
    можно вырезать фильтром нижних частот в самой колонке."""
    n = RATE * seconds
    try:
        import numpy as np
    except ImportError:
        np = None

    if np is not None:
        rng = np.random.default_rng(20260101)
        x = rng.standard_normal(n)
        k = 256
        c = np.cumsum(np.insert(x, 0, 0.0))
        x = np.pad((c[k:] - c[:-k]) / k, (k - 1, 0), mode="edge")[:n]
        x = x - x.mean()
        x = x / np.sqrt((x ** 2).mean())
        scale = 32767 * 10 ** (RMS_DBFS / 20)
        return np.clip(np.round(x * scale), -32767, 32767).astype("<i2")

    # Без numpy: короткий поток (30 с) и однополюсный фильтр — установка
    # занимает пару секунд вместо десятков.
    import random

    acc = 0.0
    rnd = random.uniform
    values = [0.0] * n
    for i in range(n):
        acc = acc * 0.9 + rnd(-1.0, 1.0) * 0.1
        values[i] = acc
    norm = (sum(v * v for v in values) / n) ** 0.5
    scale = 32767 * 10 ** (RMS_DBFS / 20) / norm
    return [int(max(-32767.0, min(32767.0, round(v * scale)))) for v in values]


def to_bytes(samples):
    try:
        import numpy as np
        block = np.repeat(np.asarray(samples).reshape(-1, 1), CHANNELS, axis=1)
        return block.astype("<i2").tobytes(), int(np.abs(block).max())
    except ImportError:
        peak = 0
        buf = bytearray(len(samples) * CHANNELS * 2)
        for i, value in enumerate(samples):
            if abs(value) > peak:
                peak = abs(value)
            struct.pack_into("<hh", buf, i * 4, value, value)
        return bytes(buf), peak


def main():
    if len(sys.argv) != 2:
        print("Использование: generate-wav.py <путь.wav>", file=sys.stderr)
        return 2

    path = os.path.expanduser(sys.argv[1])
    try:
        import numpy  # noqa: F401
        seconds = 120
    except ImportError:
        seconds = 30

    data, peak = to_bytes(smooth_noise(seconds))

    os.makedirs(os.path.dirname(path) or ".", exist_ok=True)
    with wave.open(path, "wb") as out:
        out.setnchannels(CHANNELS)
        out.setsampwidth(2)
        out.setframerate(RATE)
        out.writeframes(data)

    print(
        "Поток: %s (%d с, пик %d = %.1f дБ от полной шкалы)"
        % (path, seconds, peak, 20 * math.log10(max(peak, 1) / 32767))
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
