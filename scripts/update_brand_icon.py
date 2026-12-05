#!/usr/bin/env python3

from __future__ import annotations

import argparse
import base64
import io
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageEnhance, ImageOps


EDGE_CANDIDATES = [
    Path(r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe"),
    Path(r"C:\Program Files\Microsoft\Edge\Application\msedge.exe"),
    Path(r"C:\Program Files\Google\Chrome\Application\chrome.exe"),
]

LETTERPRESS_OPACITY = {
    "letterpress-light.svg": 0.18,
    "letterpress-dark.svg": 0.36,
    "letterpress-hcDark.svg": 0.92,
    "letterpress-hcLight.svg": 0.70,
}

COMPILED_CODE_ICON_REPLACEMENTS = {
    '.monaco-workbench .part.banner .icon-container.custom-icon{background-repeat:no-repeat;background-position:center center;background-size:16px;background-image:url("../../media/code-icon.svg");width:16px;padding:0;margin:0 6px 0 10px}':
        '.monaco-workbench .part.banner .icon-container.custom-icon{background-repeat:no-repeat;background-position:center center;background-size:16px;background-image:url("../../media/code-icon.svg");width:16px;padding:0;margin:0 6px 0 10px}.monaco-workbench.vs-dark .part.banner .icon-container.custom-icon{background-image:url("../../media/code-icon-dark.svg")}.monaco-workbench.hc-light .part.banner .icon-container.custom-icon{background-image:url("../../media/code-icon-hcLight.svg")}.monaco-workbench.hc-black .part.banner .icon-container.custom-icon{background-image:url("../../media/code-icon-hcDark.svg")}',
    '.file-icons-enabled .show-file-icons .vscode_getting_started_page-name-file-icon.file-icon:before{content:" ";background-image:url("../../media/code-icon.svg")}':
        '.file-icons-enabled .show-file-icons .vscode_getting_started_page-name-file-icon.file-icon:before{content:" ";background-image:url("../../media/code-icon.svg")}.monaco-workbench.vs-dark .file-icons-enabled .show-file-icons .vscode_getting_started_page-name-file-icon.file-icon:before{background-image:url("../../media/code-icon-dark.svg")}.monaco-workbench.hc-light .file-icons-enabled .show-file-icons .vscode_getting_started_page-name-file-icon.file-icon:before{background-image:url("../../media/code-icon-hcLight.svg")}.monaco-workbench.hc-black .file-icons-enabled .show-file-icons .vscode_getting_started_page-name-file-icon.file-icon:before{background-image:url("../../media/code-icon-hcDark.svg")}',
    '.update-tooltip .product-logo{width:48px;height:48px;border-radius:var(--vscode-cornerRadius-large);padding:5px;flex-shrink:0;background:url("../../media/code-icon.svg") center / contain no-repeat}':
        '.update-tooltip .product-logo{width:48px;height:48px;border-radius:var(--vscode-cornerRadius-large);padding:5px;flex-shrink:0;background:url("../../media/code-icon.svg") center / contain no-repeat}.monaco-workbench.vs-dark .update-tooltip .product-logo{background-image:url("../../media/code-icon-dark.svg")}.monaco-workbench.hc-light .update-tooltip .product-logo{background-image:url("../../media/code-icon-hcLight.svg")}.monaco-workbench.hc-black .update-tooltip .product-logo{background-image:url("../../media/code-icon-hcDark.svg")}',
    '.file-icons-enabled .show-file-icons .vs_code_editor_walkthrough\\.md-name-file-icon.md-ext-file-icon.ext-file-icon.markdown-lang-file-icon.file-icon:before{content:" ";background-image:url("../../media/code-icon.svg")}':
        '.file-icons-enabled .show-file-icons .vs_code_editor_walkthrough\\.md-name-file-icon.md-ext-file-icon.ext-file-icon.markdown-lang-file-icon.file-icon:before{content:" ";background-image:url("../../media/code-icon.svg")}.monaco-workbench.vs-dark .file-icons-enabled .show-file-icons .vs_code_editor_walkthrough\\.md-name-file-icon.md-ext-file-icon.ext-file-icon.markdown-lang-file-icon.file-icon:before{background-image:url("../../media/code-icon-dark.svg")}.monaco-workbench.hc-light .file-icons-enabled .show-file-icons .vs_code_editor_walkthrough\\.md-name-file-icon.md-ext-file-icon.ext-file-icon.markdown-lang-file-icon.file-icon:before{background-image:url("../../media/code-icon-hcLight.svg")}.monaco-workbench.hc-black .file-icons-enabled .show-file-icons .vs_code_editor_walkthrough\\.md-name-file-icon.md-ext-file-icon.ext-file-icon.markdown-lang-file-icon.file-icon:before{background-image:url("../../media/code-icon-hcDark.svg")}',
    '.monaco-workbench .part.titlebar>.titlebar-container>.titlebar-left>.window-appicon:not(.codicon){background-image:url("../../media/code-icon.svg");background-repeat:no-repeat;background-position:center center;background-size:16px}':
        '.monaco-workbench .part.titlebar>.titlebar-container>.titlebar-left>.window-appicon:not(.codicon){background-image:url("../../media/code-icon.svg");background-repeat:no-repeat;background-position:center center;background-size:16px}.monaco-workbench.vs-dark .part.titlebar>.titlebar-container>.titlebar-left>.window-appicon:not(.codicon){background-image:url("../../media/code-icon-dark.svg")}.monaco-workbench.hc-light .part.titlebar>.titlebar-container>.titlebar-left>.window-appicon:not(.codicon){background-image:url("../../media/code-icon-hcLight.svg")}.monaco-workbench.hc-black .part.titlebar>.titlebar-container>.titlebar-left>.window-appicon:not(.codicon){background-image:url("../../media/code-icon-hcDark.svg")}',
}


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Generate CitrusTerm icon assets from an SVG.")
    parser.add_argument("--input", required=True, help="Path to the source SVG.")
    parser.add_argument("--root", default=str(Path(__file__).resolve().parents[1]), help="Workspace root.")
    parser.add_argument("--padding", type=float, default=0.12, help="Outer padding ratio for final square icons.")
    parser.add_argument("--render-size", type=int, default=2048, help="Temporary browser render size.")
    parser.add_argument("--master-size", type=int, default=1024, help="Normalized square master icon size.")
    parser.add_argument("--preview-dir", default="", help="Optional directory for preview/debug output.")
    return parser.parse_args()


def find_browser() -> Path:
    for candidate in EDGE_CANDIDATES:
        if candidate.exists():
            return candidate
    raise FileNotFoundError("Could not find Edge or Chrome for SVG rendering.")


def strip_background(svg_text: str) -> str:
    full_canvas = re.compile(
        r"<g><path[^>]*fill=\"#f9f9f9\"[^>]*2559\.5,2559\.5[^>]*/></g>\s*",
        re.IGNORECASE,
    )
    stripped, count = full_canvas.subn("", svg_text, count=1)
    return stripped if count else svg_text


def render_svg(browser: Path, svg_path: Path, out_png: Path, render_size: int) -> None:
    html_path = out_png.with_suffix(".html")
    html = f"""<!doctype html>
<html>
<body style="margin:0;display:flex;align-items:center;justify-content:center;width:100vw;height:100vh;background:transparent;overflow:hidden;">
  <img src="{svg_path.as_uri()}" style="width:92%;height:92%;object-fit:contain;" />
</body>
</html>
"""
    html_path.write_text(html, encoding="utf-8")

    subprocess.run(
        [
            str(browser),
            "--headless",
            "--disable-gpu",
            "--default-background-color=00000000",
            f"--screenshot={out_png}",
            f"--window-size={render_size},{render_size}",
            html_path.as_uri(),
        ],
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def normalize_icon(rendered_png: Path, output_png: Path, master_size: int, padding: float) -> None:
    image = Image.open(rendered_png).convert("RGBA")
    alpha = image.getchannel("A")
    bbox = alpha.getbbox()
    if not bbox:
        raise RuntimeError("Rendered icon is empty.")

    cropped = image.crop(bbox)
    canvas = Image.new("RGBA", (master_size, master_size), (0, 0, 0, 0))

    inner = int(round(master_size * (1 - padding * 2)))
    inner = max(1, inner)
    resized = Image.new("RGBA", (inner, inner), (0, 0, 0, 0))
    fit = Image.new("RGBA", (inner, inner), (0, 0, 0, 0))
    source = cropped.copy()
    source.thumbnail((inner, inner), Image.Resampling.LANCZOS)
    offset = ((inner - source.width) // 2, (inner - source.height) // 2)
    fit.alpha_composite(source, offset)

    outer_offset = ((master_size - inner) // 2, (master_size - inner) // 2)
    canvas.alpha_composite(fit, outer_offset)
    output_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(output_png)


def save_png(master: Image.Image, path: Path, size: int) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    image = master.resize((size, size), Image.Resampling.LANCZOS)
    image.save(path)


def save_ico(master: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    icon_sizes = [(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (150, 150), (256, 256)]
    master.save(path, sizes=icon_sizes)


def save_icns(master: Image.Image, path: Path) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    try:
        master.save(path)
    except Exception:
        pass


def image_to_bytes(image: Image.Image) -> bytes:
    buffer = io.BytesIO()
    image.save(buffer, format="PNG")
    return buffer.getvalue()


def create_theme_variant(master: Image.Image, theme: str) -> Image.Image:
    alpha = master.getchannel("A")
    rgb = master.convert("RGB")

    if theme == "dark":
        variant = ImageOps.colorize(ImageOps.grayscale(rgb), black="#5d3b17", white="#ffd694")
        variant = ImageEnhance.Color(variant).enhance(0.82)
        variant = ImageEnhance.Contrast(variant).enhance(1.08)
        variant = ImageEnhance.Brightness(variant).enhance(0.98)
    elif theme == "hc_dark":
        variant = ImageOps.colorize(ImageOps.grayscale(rgb), black="#51310f", white="#fff6dc")
        variant = ImageEnhance.Contrast(variant).enhance(1.28)
        variant = ImageEnhance.Brightness(variant).enhance(1.08)
    elif theme == "hc_light":
        variant = ImageEnhance.Contrast(rgb).enhance(1.12)
        variant = ImageEnhance.Color(variant).enhance(1.04)
        variant = ImageEnhance.Brightness(variant).enhance(0.96)
    else:
        raise ValueError(f"Unknown theme variant: {theme}")

    themed = variant.convert("RGBA")
    themed.putalpha(alpha)
    return themed


def write_svg_image(path: Path, png_bytes: bytes, width: int, height: int, x: int = 0, y: int = 0, opacity: float | None = None) -> None:
    encoded = base64.b64encode(png_bytes).decode("ascii")
    opacity_attr = f' opacity="{opacity}"' if opacity is not None else ""
    content = (
        f'<svg width="{width}" height="{height}" viewBox="0 0 {width} {height}" xmlns="http://www.w3.org/2000/svg">\n'
        f'  <image href="data:image/png;base64,{encoded}" x="{x}" y="{y}" width="{width - x * 2}" height="{height - y * 2}"{opacity_attr} preserveAspectRatio="xMidYMid meet"/>\n'
        f"</svg>\n"
    )
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(content, encoding="utf-8")


def copy_if_exists(source: Path, target: Path) -> None:
    if source.exists():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(source, target)


def patch_compiled_css(css_path: Path) -> None:
    if not css_path.exists():
        return

    text = css_path.read_text(encoding="utf-8")
    updated = text
    for old, new in COMPILED_CODE_ICON_REPLACEMENTS.items():
        updated = updated.replace(old, new)

    if updated != text:
        css_path.write_text(updated, encoding="utf-8")


def main() -> int:
    args = parse_args()
    root = Path(args.root).resolve()
    input_svg = Path(args.input).resolve()
    if not input_svg.exists():
        raise FileNotFoundError(f"Missing input SVG: {input_svg}")

    browser = find_browser()
    preview_dir = Path(args.preview_dir).resolve() if args.preview_dir else root / "branding" / "generated"
    preview_dir.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="citrusterm-icon-") as temp_dir_str:
        temp_dir = Path(temp_dir_str)
        transparent_svg = temp_dir / "icon-transparent.svg"
        rendered_png = temp_dir / "rendered.png"
        master_png = temp_dir / "master.png"

        svg_text = input_svg.read_text(encoding="utf-8")
        transparent_svg.write_text(strip_background(svg_text), encoding="utf-8")

        render_svg(browser, transparent_svg, rendered_png, args.render_size)
        normalize_icon(rendered_png, master_png, args.master_size, args.padding)

        master = Image.open(master_png).convert("RGBA")
        master_dark = create_theme_variant(master, "dark")
        master_hc_dark = create_theme_variant(master, "hc_dark")
        master_hc_light = create_theme_variant(master, "hc_light")

        master_bytes = master_png.read_bytes()
        preview_master_dark = preview_dir / "citrusterm-icon-master-dark.png"
        preview_master_hc_dark = preview_dir / "citrusterm-icon-master-hcDark.png"
        preview_master_hc_light = preview_dir / "citrusterm-icon-master-hcLight.png"
        master_dark.save(preview_master_dark)
        master_hc_dark.save(preview_master_hc_dark)
        master_hc_light.save(preview_master_hc_light)

        branding_dir = root / "branding" / "assets"
        save_ico(master, branding_dir / "win32" / "code.ico")
        save_png(master, branding_dir / "win32" / "code_70x70.png", 70)
        save_png(master, branding_dir / "win32" / "code_150x150.png", 150)
        save_icns(master, branding_dir / "darwin" / "code.icns")
        save_png(master, branding_dir / "linux" / "code.png", 512)
        save_png(master, branding_dir / "server" / "code-192.png", 192)
        save_png(master, branding_dir / "server" / "code-512.png", 512)
        save_ico(master, branding_dir / "server" / "favicon.ico")

        preview_master = preview_dir / "citrusterm-icon-master.png"
        shutil.copyfile(master_png, preview_master)

        source_vscode = root / "upstream" / "vscode"
        code_icon = source_vscode / "src" / "vs" / "workbench" / "browser" / "media" / "code-icon.svg"
        code_icon_dark = source_vscode / "src" / "vs" / "workbench" / "browser" / "media" / "code-icon-dark.svg"
        code_icon_hc_light = source_vscode / "src" / "vs" / "workbench" / "browser" / "media" / "code-icon-hcLight.svg"
        code_icon_hc_dark = source_vscode / "src" / "vs" / "workbench" / "browser" / "media" / "code-icon-hcDark.svg"
        write_svg_image(code_icon, master_bytes, 150, 150)
        write_svg_image(code_icon_dark, image_to_bytes(master_dark), 150, 150)
        write_svg_image(code_icon_hc_light, image_to_bytes(master_hc_light), 150, 150)
        write_svg_image(code_icon_hc_dark, image_to_bytes(master_hc_dark), 150, 150)

        editor_media = source_vscode / "src" / "vs" / "workbench" / "browser" / "parts" / "editor" / "media"
        letterpress_variants = {
            "letterpress-light.svg": master_bytes,
            "letterpress-dark.svg": image_to_bytes(master_dark),
            "letterpress-hcDark.svg": image_to_bytes(master_hc_dark),
            "letterpress-hcLight.svg": image_to_bytes(master_hc_light),
        }
        for filename, opacity in LETTERPRESS_OPACITY.items():
            write_svg_image(editor_media / filename, letterpress_variants[filename], 260, 260, x=24, y=24, opacity=opacity)

        product_root = root / "upstream" / "VSCode-win32-x64" / "resources" / "app"
        if product_root.exists():
            copy_if_exists(branding_dir / "win32" / "code.ico", product_root / "resources" / "win32" / "code.ico")
            copy_if_exists(branding_dir / "win32" / "code_70x70.png", product_root / "resources" / "win32" / "code_70x70.png")
            copy_if_exists(branding_dir / "win32" / "code_150x150.png", product_root / "resources" / "win32" / "code_150x150.png")
            copy_if_exists(code_icon, product_root / "out" / "media" / "code-icon.svg")
            copy_if_exists(code_icon_dark, product_root / "out" / "media" / "code-icon-dark.svg")
            copy_if_exists(code_icon_hc_light, product_root / "out" / "media" / "code-icon-hcLight.svg")
            copy_if_exists(code_icon_hc_dark, product_root / "out" / "media" / "code-icon-hcDark.svg")
            copy_if_exists(code_icon, product_root / "out" / "vs" / "workbench" / "browser" / "media" / "code-icon.svg")
            copy_if_exists(code_icon_dark, product_root / "out" / "vs" / "workbench" / "browser" / "media" / "code-icon-dark.svg")
            copy_if_exists(code_icon_hc_light, product_root / "out" / "vs" / "workbench" / "browser" / "media" / "code-icon-hcLight.svg")
            copy_if_exists(code_icon_hc_dark, product_root / "out" / "vs" / "workbench" / "browser" / "media" / "code-icon-hcDark.svg")
            for filename in LETTERPRESS_OPACITY:
                copy_if_exists(editor_media / filename, product_root / "out" / "media" / filename)
                copy_if_exists(
                    editor_media / filename,
                    product_root / "out" / "vs" / "workbench" / "browser" / "parts" / "editor" / "media" / filename,
                )
            patch_compiled_css(product_root / "out" / "vs" / "workbench" / "workbench.desktop.main.css")
            patch_compiled_css(product_root / "out" / "vs" / "sessions" / "sessions.desktop.main.css")

        print(f"Updated icon assets from {input_svg}")
        print(f"Preview: {preview_master}")
        return 0


if __name__ == "__main__":
    sys.exit(main())
