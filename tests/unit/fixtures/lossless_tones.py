"""
Writes assets/tone.flac, assets/tone.aiff and assets/tone.au, the samples of assets/tone.wav in the lossless
formats SDL_sound decodes, for AudioBufferFormatTest. No encoder is needed: the FLAC holds its samples verbatim, in
three frames, the last shorter than the others.

    python -I tests/unit/fixtures/lossless_tones.py
"""

import os
import struct
import wave

HERE = os.path.dirname(os.path.abspath(__file__))
ASSETS = os.path.join(HERE, "..", "assets")


def read_tone():
    with wave.open(os.path.join(ASSETS, "tone.wav")) as source:
        assert source.getnchannels() == 1 and source.getsampwidth() == 2
        rate = source.getframerate()
        frames = source.readframes(source.getnframes())
    samples = list(struct.unpack("<%dh" % (len(frames) // 2), frames))
    return rate, samples


class Bits:
    def __init__(self):
        self.data = bytearray()
        self.value = 0
        self.count = 0

    def write(self, value, bits):
        for i in range(bits - 1, -1, -1):
            self.value = (self.value << 1) | ((value >> i) & 1)
            self.count += 1
            if self.count == 8:
                self.data.append(self.value)
                self.value = 0
                self.count = 0

    def align(self):
        while self.count != 0:
            self.write(0, 1)


def crc8(data):
    crc = 0
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = ((crc << 1) ^ 0x07) & 0xFF if crc & 0x80 else (crc << 1) & 0xFF
    return crc


def crc16(data):
    crc = 0
    for byte in data:
        crc ^= byte << 8
        for _ in range(8):
            crc = ((crc << 1) ^ 0x8005) & 0xFFFF if crc & 0x8000 else (crc << 1) & 0xFFFF
    return crc


def flac(rate, samples, block=1024):
    out = bytearray(b"fLaC")

    info = Bits()
    info.write(block, 16)  # smallest block, but for the last
    info.write(block, 16)  # largest block
    info.write(0, 24)  # smallest frame, unknown
    info.write(0, 24)  # largest frame, unknown
    info.write(rate, 20)
    info.write(0, 3)  # one channel
    info.write(15, 5)  # 16 bits a sample
    info.write(len(samples), 36)
    info.write(0, 64)  # no MD5
    info.write(0, 64)
    out += bytes([0x80, 0, 0, 34]) + info.data  # the last metadata block, STREAMINFO, 34 bytes

    for number, start in enumerate(range(0, len(samples), block)):
        part = samples[start:start + block]
        assert number < 128
        header = Bits()
        header.write(0b11111111111110, 14)
        header.write(0, 1)
        header.write(0, 1)  # fixed block size
        if len(part) == block:
            header.write({1024: 0b1010, 2048: 0b1011, 4096: 0b1100}[block], 4)
        else:
            header.write(0b0111, 4)  # the block size, less one, in 16 bits after the frame number
        header.write(0b0000, 4)  # the sample rate from STREAMINFO
        header.write(0b0000, 4)  # one channel
        header.write(0b100, 3)  # 16 bits a sample
        header.write(0, 1)
        header.write(number, 8)  # the frame number, UTF-8 coded, below 128
        if len(part) != block:
            header.write(len(part) - 1, 16)
        frame = bytearray(header.data)
        frame.append(crc8(frame))

        body = Bits()
        body.write(0, 1)
        body.write(0b000001, 6)  # VERBATIM
        body.write(0, 1)  # no wasted bits
        for sample in part:
            body.write(sample & 0xFFFF, 16)
        body.align()
        frame += body.data
        frame += struct.pack(">H", crc16(frame))
        out += frame

    return bytes(out)


def extended(value):
    # An 80-bit IEEE 754 extended float, as AIFF gives its sample rate
    exponent = 16383 + 63
    mantissa = int(value)
    while mantissa < (1 << 63):
        mantissa <<= 1
        exponent -= 1
    return struct.pack(">HQ", exponent, mantissa)


def aiff(rate, samples):
    data = struct.pack(">%dh" % len(samples), *samples)
    comm = struct.pack(">hIh", 1, len(samples), 16) + extended(rate)
    ssnd = struct.pack(">II", 0, 0) + data
    body = b"AIFF" + b"COMM" + struct.pack(">I", len(comm)) + comm + b"SSND" + struct.pack(">I", len(ssnd)) + ssnd
    return b"FORM" + struct.pack(">I", len(body)) + body


def au(rate, samples):
    data = struct.pack(">%dh" % len(samples), *samples)
    # Linear 16-bit PCM is encoding 3
    return b".snd" + struct.pack(">IIIII", 24, len(data), 3, rate, 1) + data


def main():
    rate, samples = read_tone()
    for name, data in (("tone.flac", flac(rate, samples)), ("tone.aiff", aiff(rate, samples)), ("tone.au", au(rate, samples))):
        with open(os.path.join(ASSETS, name), "wb") as output:
            output.write(data)
        print(name, len(data), "bytes")


if __name__ == "__main__":
    main()
