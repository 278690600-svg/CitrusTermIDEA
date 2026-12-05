from __future__ import annotations

from pathlib import Path
from typing import Iterable

from PIL import Image, ImageDraw


ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / "branding" / "assets"
ORANGE = "#FF7A00"
WHITE = "#FFFFFF"


def ensure_dirs() -> None:
    for relative in ("win32", "darwin", "linux", "server"):
        (ASSETS / relative).mkdir(parents=True, exist_ok=True)


def draw_citrusterm_logo(size: int) -> Image.Image:
    image = Image.new("RGBA", (size, size), (255, 255, 255, 0))
    draw = ImageDraw.Draw(image)
    scale = size / 128

    def xy(value: float) -> float:
        return value * scale

    draw.ellipse((xy(16), xy(18), xy(102), xy(104)), outline=ORANGE, width=max(4, round(6 * scale)))
    draw.ellipse((xy(31), xy(33), xy(87), xy(89)), outline=ORANGE, width=max(3, round(5 * scale)))

    draw.line((xy(44), xy(72), xy(78), xy(37)), fill=ORANGE, width=max(5, round(7 * scale)))
    draw.polygon(
        [
            (xy(76), xy(35)),
            (xy(91), xy(27)),
            (xy(84), xy(42)),
        ],
        fill=ORANGE,
    )

    draw.arc((xy(67), xy(30), xy(106), xy(84)), start=305, end=62, fill=ORANGE, width=max(4, round(6 * scale)))
    draw.arc((xy(72), xy(58), xy(106), xy(105)), start=175, end=320, fill=ORANGE, width=max(4, round(6 * scale)))
    draw.arc((xy(57), xy(73), xy(93), xy(112)), start=210, end=336, fill=ORANGE, width=max(4, round(6 * scale)))

    leaf = [
        (xy(78), xy(14)),
        (xy(89), xy(17)),
        (xy(98), xy(27)),
        (xy(88), xy(24)),
        (xy(80), xy(29)),
    ]
    draw.polygon(leaf, fill=ORANGE)
    draw.line((xy(83), xy(19), xy(90), xy(27)), fill=WHITE, width=max(1, round(2 * scale)))

    return image


def write_png(path: Path, size: int) -> None:
    draw_citrusterm_logo(size).save(path, format="PNG")


def write_ico(path: Path, sizes: Iterable[int]) -> None:
    largest = max(sizes)
    image = draw_citrusterm_logo(largest)
    image.save(path, format="ICO", sizes=[(size, size) for size in sizes])


def write_icns(path: Path) -> None:
    image = draw_citrusterm_logo(1024)
    image.save(path, format="ICNS")


def main() -> None:
    ensure_dirs()
    write_ico(ASSETS / "win32" / "code.ico", (16, 24, 32, 48, 64, 128, 256))
    write_png(ASSETS / "win32" / "code_70x70.png", 70)
    write_png(ASSETS / "win32" / "code_150x150.png", 150)
    write_icns(ASSETS / "darwin" / "code.icns")
    write_png(ASSETS / "linux" / "code.png", 512)
    write_png(ASSETS / "server" / "code-192.png", 192)
    write_png(ASSETS / "server" / "code-512.png", 512)
    write_ico(ASSETS / "server" / "favicon.ico", (16, 32, 48, 64))
    print(f"Generated CitrusTerm branding assets in {ASSETS}")


if __name__ == "__main__":
    main()
