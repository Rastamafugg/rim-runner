"""Build the PMODE 4 fleet movie and its banked 6809 player."""

from collections import Counter, defaultdict, deque
from pathlib import Path
import os
import re
import struct
import subprocess
import sys
import tempfile

FPS = 12
FRAME_COUNT = 45 * FPS
FRAME_BYTES = 6144
BANK_BYTES = 0x4000
# CoCo 3 maps the GIME's common RAM at $FE00 over the cartridge.
BANK_PAYLOAD = 0x3E00
DICTIONARY_OFFSET = 0x240
STREAM_OFFSET = 0x400
DICTIONARY_SIZE = 208
# $0600-$0FDF leaves 32 bytes below the initial stack at $1000.
SCRATCH_BYTES = 0x9E0
ROOT = Path(__file__).resolve().parents[1]


def changes(frames):
    blank = bytes(FRAME_BYTES)
    for i, frame in enumerate(frames + frames[:2]):
        reference = frames[i - 2] if i >= 2 else blank
        last = -1
        tokens = []
        for address, (old, new) in enumerate(zip(reference, frame)):
            if old != new:
                tokens.append((address - last - 1, old ^ new))
                last = address
        yield tokens


def opcodes(changes, codes):
    out = bytearray()
    for skip, mask in changes:
        code = codes.get((skip, mask))
        if code is not None:
            out.append(code)
        elif skip < 254 - DICTIONARY_SIZE:
            out.extend((DICTIONARY_SIZE + skip, mask))
        else:
            out.extend((254, skip >> 8, skip & 255, mask))
    out.append(255)
    return bytes(out)


def compress(data):
    """Compress a frame's opcodes with literals and overlapping LZ copies."""
    recent = defaultdict(lambda: deque(maxlen=32))
    matches = []
    for position in range(len(data)):
        short_length = long_length = short_distance = long_distance = 0
        key = data[position:position + 2]
        if len(key) == 2:
            for previous in reversed(recent[key]):
                distance = position - previous
                if distance > 2048:
                    break
                limit = min(18, len(data) - position)
                length = 2
                while length < limit and data[previous + length] == data[position + length]:
                    length += 1
                if distance <= 16 and min(5, length) > short_length:
                    short_length, short_distance = min(5, length), distance
                if length > long_length:
                    long_length, long_distance = length, distance
                if length == 18 and (distance <= 16 or short_length):
                    break
            recent[key].append(position)
        matches.append((short_length, short_distance, long_length, long_distance))

    costs = [0] * (len(data) + 1)
    choices = [None] * len(data)
    literals = deque([len(data)])
    for position in reversed(range(len(data))):
        # A monotonically ordered window finds the cheapest literal run.
        while literals[0] > position + 64:
            literals.popleft()
        end = literals[0]
        cost, count, distance = costs[end] + end - position + 1, end - position, 0
        short_length, short_distance, long_length, long_distance = matches[position]
        for length in range(2, short_length + 1):
            candidate = 1 + costs[position + length]
            if candidate <= cost:
                cost, count, distance = candidate, length, short_distance
        for length in range(3, long_length + 1):
            candidate = 2 + costs[position + length]
            if candidate < cost:
                cost, count, distance = candidate, length, long_distance
        costs[position] = cost
        choices[position] = count, distance
        while literals and costs[literals[-1]] + literals[-1] >= cost + position:
            literals.pop()
        literals.append(position)

    out = bytearray()
    position = 0
    while position < len(data):
        count, distance = choices[position]
        if not distance:
            out.append(count - 1)
            out.extend(data[position:position + count])
        elif distance <= 16 and count <= 5:
            out.append(0x40 | ((count - 2) << 4) | (distance - 1))
        else:
            out.extend((0x80 | ((count - 3) << 3) | ((distance - 1) >> 8),
                        (distance - 1) & 255))
        position += count
    return bytes(out)


def unpack(data):
    dest = bytearray()
    index = 0
    while index < len(data):
        code = data[index]
        index += 1
        if code < 64:
            end = index + code + 1
            if end > len(data):
                raise ValueError("Truncated movie literal")
            dest.extend(data[index:end])
            index = end
        else:
            if code < 128:
                count, distance = ((code >> 4) & 3) + 2, (code & 15) + 1
            else:
                count = ((code >> 3) & 15) + 3
                distance = ((code & 7) << 8) + data[index] + 1
                index += 1
            for _ in range(count):
                dest.append(dest[-distance])
    return dest


def split_packet(data, capacity):
    end = 0
    while end < len(data):
        code = data[end]
        size = code + 2 if code < 64 else 1 if code < 128 else 2
        if end + size > capacity:
            break
        end += size
    return data[:end], data[end:]


def verify(rom, frames):
    """Read the actual bank image and check every reconstructed PMODE page."""
    buffers = [bytearray(FRAME_BYTES), bytearray(FRAME_BYTES)]
    table = rom[DICTIONARY_OFFSET:DICTIONARY_OFFSET + 2 * DICTIONARY_SIZE]
    bank, offset = 0, STREAM_OFFSET
    for frame, expected in enumerate(frames + frames[:2]):
        start = bank * BANK_BYTES + offset
        size = struct.unpack_from(">H", rom, start)[0]
        if not size:
            bank, offset = bank + 1, 0
            start = bank * BANK_BYTES
            size = struct.unpack_from(">H", rom, start)[0]
        count = size & 0x7FFF
        assert count and offset + 2 + count <= BANK_PAYLOAD
        packed = rom[start + 2:start + 2 + count]
        offset += 2 + count
        if size & 0x8000:
            bank += 1
            start = bank * BANK_BYTES
            count = struct.unpack_from(">H", rom, start)[0]
            assert 0 < count <= BANK_PAYLOAD - 2
            packed += rom[start + 2:start + 2 + count]
            offset = 2 + count
        data = iter(unpack(packed))
        page = buffers[frame % 2]
        address = 0
        for code in data:
            if code == 255:
                break
            if code < DICTIONARY_SIZE:
                skip, mask = table[2 * code:2 * code + 2]
            else:
                skip = next(data) * 256 + next(data) if code == 254 else code - DICTIONARY_SIZE
                mask = next(data)
            address += skip
            page[address] ^= mask
            address += 1
        else:
            raise ValueError(f"Missing terminator in frame {frame}")
        assert next(data, None) is None and page == expected, f"Bad frame {frame}"


def assemble(work):
    assembler = ["wsl", "lwasm"] if os.name == "nt" else ["lwasm"]
    result = subprocess.run(
        [*assembler, "--6809", "--format=raw", f"-DMOVIE_FRAMES={FRAME_COUNT}",
         f"-DMOVIE_TICKS={60 // FPS}", "--output=player.raw", "--symbol-dump=player.sym",
         "../../src/movie_player.asm"], cwd=work, capture_output=True, text=True, check=True,
    )
    if re.search(r"\bwarning\b", result.stderr + result.stdout, re.IGNORECASE):
        raise RuntimeError(result.stderr + result.stdout)
    return (work / "player.raw").read_bytes(), (work / "player.sym").read_bytes()


def main():
    build = ROOT / "build"
    build.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="movie-", dir=build) as directory:
        work = Path(directory)
        bitmaps = work / "frames.raw"
        subprocess.run([sys.executable, "tools/build_flythrough.py"], cwd=ROOT, check=True)
        subprocess.run(["node", "tools/render_movie.cjs", str(FPS), str(bitmaps)], cwd=ROOT, check=True)
        raw = bitmaps.read_bytes()
        assert len(raw) == FRAME_COUNT * FRAME_BYTES
        frames = [raw[i:i + FRAME_BYTES] for i in range(0, len(raw), FRAME_BYTES)]
        deltas = list(changes(frames))
        frequency = Counter(pair for frame in deltas for pair in frame if pair[0] < 128)
        dictionary = [pair for pair, _ in frequency.most_common(DICTIONARY_SIZE)]
        codes = {pair: index for index, pair in enumerate(dictionary)}
        commands = [opcodes(frame, codes) for frame in deltas]
        assert max(map(len, commands)) <= SCRATCH_BYTES
        packed = [compress(frame) for frame in commands]
        try:
            player, symbols = assemble(work)
        except subprocess.CalledProcessError as exc:
            raise SystemExit(exc.stderr + exc.stdout)

    assert len(player) <= DICTIONARY_OFFSET
    assert STREAM_OFFSET + sum(len(packet) + 2 for packet in packed[:2]) < BANK_PAYLOAD
    image = bytearray(b"\xff" * BANK_BYTES)
    image[:len(player)] = player
    image[DICTIONARY_OFFSET:DICTIONARY_OFFSET + 2 * DICTIONARY_SIZE] = bytes(
        value for entry in dictionary for value in entry
    )
    bank, offset, extra_headers = 0, STREAM_OFFSET, 0
    for frame in packed:
        if offset + 2 + len(frame) + 2 > BANK_PAYLOAD:
            end = bank * BANK_BYTES + offset
            head, tail = split_packet(frame, min(len(frame) - 1, BANK_PAYLOAD - offset - 3))
            if head:
                struct.pack_into(">H", image, end, 0x8000 | len(head))
                image[end + 2:end + 2 + len(head)] = head
                frame = tail
            else:
                image[end:end + 2] = b"\0\0"
            image.extend(b"\xff" * BANK_BYTES)
            bank, offset = bank + 1, 0
            extra_headers += 1
        start = bank * BANK_BYTES + offset
        struct.pack_into(">H", image, start, len(frame))
        image[start + 2:start + 2 + len(frame)] = frame
        offset += 2 + len(frame)
    banks = max(16, 1 << bank.bit_length())
    if banks > 32:
        raise ValueError(f"Movie stream {sum(map(len, packed)):,} bytes spans {bank + 1} banks")
    image.extend(b"\xff" * (banks * BANK_BYTES - len(image)))
    verify(image, frames)
    (build / "rimrunner-movie.rom").write_bytes(image)
    (build / "rimrunner-movie.sym").write_bytes(symbols)
    size = sum(map(len, packed))
    records = size + 2 * (len(packed) + extra_headers)
    print(f"{FRAME_COUNT} frames at {FPS} FPS, {FRAME_COUNT / FPS:g} seconds")
    print(f"{size:,} compressed bytes, {records:,} with frame lengths and bank markers")
    print(f"{len(image):,} ROM bytes, {bank + 1} used banks / {banks} total, {len(player)} boot + player bytes")


if __name__ == "__main__":
    main()
