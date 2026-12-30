#!/usr/bin/env python3
"""Generate Windows multi-size AppIcon.ico for CatchMoon_Study.

Uses Python 3 standard library plus macOS built-in `swift -` (CoreGraphics)
and `sips` (zero third-party packages). Renders a crisp 256x256 rounded-tile
icon from `public/touch-icon.png` matching the warm cream paper background
(#fbf7f1), continuous rounded corners, and subtle warm inner border (#e1cec2)
of the macOS icon, resizes to [16, 24, 32, 48, 64, 128, 256], and packs all
7 PNG frames into a standard Windows ICO container.
"""

from __future__ import annotations

import argparse
import os
import shutil
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ICO_SIZES: list[int] = [16, 24, 32, 48, 64, 128, 256]

SWIFT_RENDER_SOURCE = r"""
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let env = ProcessInfo.processInfo.environment
guard let inputPath = env["ICON_INPUT_PATH"],
      let outputPath = env["ICON_OUTPUT_PATH"] else {
    fputs("Error: ICON_INPUT_PATH and ICON_OUTPUT_PATH must be set.\n", stderr)
    exit(1)
}

let inputURL = URL(fileURLWithPath: inputPath)
guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, nil),
      let sourceImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    fputs("Error: Unable to load input image at \(inputPath)\n", stderr)
    exit(1)
}

let canvasSize: Int = 256
let size = CGFloat(canvasSize)
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)

guard let ctx = CGContext(
    data: nil,
    width: canvasSize,
    height: canvasSize,
    bitsPerComponent: 8,
    bytesPerRow: canvasSize * 4,
    space: colorSpace,
    bitmapInfo: bitmapInfo.rawValue
) else {
    fputs("Error: Failed to create CGContext.\n", stderr)
    exit(1)
}

ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)
ctx.interpolationQuality = .high
ctx.clear(CGRect(x: 0, y: 0, width: size, height: size))

// Crisp Windows desktop icon proportions on 256x256 canvas
let inset: CGFloat = 12.0
let tileRect = CGRect(x: inset, y: inset, width: size - inset * 2.0, height: size - inset * 2.0)
let cornerRadius: CGFloat = 48.0

func makeContinuousRoundedRectPath(_ rect: CGRect, radius r: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let minX = rect.minX
    let maxX = rect.maxX
    let minY = rect.minY
    let maxY = rect.maxY

    let k = min(r * 1.28, min(rect.width, rect.height) * 0.5)
    let c1 = r * 0.52
    let c2 = r * 0.14

    path.move(to: CGPoint(x: maxX - k, y: minY))
    path.addCurve(
        to: CGPoint(x: maxX, y: minY + k),
        control1: CGPoint(x: maxX - c1, y: minY + c2 * 0.25),
        control2: CGPoint(x: maxX - c2 * 0.25, y: minY + c1)
    )
    path.addLine(to: CGPoint(x: maxX, y: maxY - k))
    path.addCurve(
        to: CGPoint(x: maxX - k, y: maxY),
        control1: CGPoint(x: maxX - c2 * 0.25, y: maxY - c1),
        control2: CGPoint(x: maxX - c1, y: maxY - c2 * 0.25)
    )
    path.addLine(to: CGPoint(x: minX + k, y: maxY))
    path.addCurve(
        to: CGPoint(x: minX, y: maxY - k),
        control1: CGPoint(x: minX + c1, y: maxY - c2 * 0.25),
        control2: CGPoint(x: minX + c2 * 0.25, y: maxY - c1)
    )
    path.addLine(to: CGPoint(x: minX, y: minY + k))
    path.addCurve(
        to: CGPoint(x: minX + k, y: minY),
        control1: CGPoint(x: minX + c2 * 0.25, y: minY + c1),
        control2: CGPoint(x: minX + c1, y: minY + c2 * 0.25)
    )
    path.closeSubpath()
    return path
}

let tilePath = makeContinuousRoundedRectPath(tileRect, radius: cornerRadius)

// Warm cream paper background (#fbf7f1)
let creamColor = CGColor(
    colorSpace: colorSpace,
    components: [251.0 / 255.0, 247.0 / 255.0, 241.0 / 255.0, 1.0]
)!

// Subtle warm drop shadow beneath the rounded tile
let shadowColor = CGColor(
    colorSpace: colorSpace,
    components: [45.0 / 255.0, 32.0 / 255.0, 24.0 / 255.0, 0.22]
)!

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 6, color: shadowColor)
ctx.setFillColor(creamColor)
ctx.addPath(tilePath)
ctx.fillPath()
ctx.restoreGState()

// Clip to the rounded tile and draw artwork over the warm paper fill
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()

ctx.setFillColor(creamColor)
ctx.fill(tileRect)

let srcW = CGFloat(sourceImage.width)
let srcH = CGFloat(sourceImage.height)
let scale = max(tileRect.width / srcW, tileRect.height / srcH)
let drawW = srcW * scale
let drawH = srcH * scale
let drawRect = CGRect(
    x: tileRect.midX - drawW * 0.5,
    y: tileRect.midY - drawH * 0.5,
    width: drawW,
    height: drawH
)
ctx.draw(sourceImage, in: drawRect)

// Subtle warm inner border (#e1cec2 @ 65% opacity)
let strokeColor = CGColor(
    colorSpace: colorSpace,
    components: [225.0 / 255.0, 206.0 / 255.0, 194.0 / 255.0, 0.65]
)!
ctx.setStrokeColor(strokeColor)
ctx.setLineWidth(3.0)
ctx.addPath(tilePath)
ctx.strokePath()

ctx.restoreGState()

guard let rendered = ctx.makeImage() else {
    fputs("Error: Failed to render CGImage.\n", stderr)
    exit(1)
}

let outputURL = URL(fileURLWithPath: outputPath)
guard let destination = CGImageDestinationCreateWithURL(
    outputURL as CFURL,
    UTType.png.identifier as CFString,
    1,
    nil
) else {
    fputs("Error: Failed to create PNG destination at \(outputPath)\n", stderr)
    exit(1)
}

CGImageDestinationAddImage(destination, rendered, nil)
if !CGImageDestinationFinalize(destination) {
    fputs("Error: Failed to write PNG to \(outputPath)\n", stderr)
    exit(1)
}
"""


def run_checked(
    cmd: list[str],
    *,
    input_text: str | None = None,
    env: dict[str, str] | None = None,
) -> None:
    result = subprocess.run(
        cmd,
        input=input_text,
        text=True,
        capture_output=True,
        env=env,
    )
    if result.returncode != 0:
        sys.stderr.write(f"Command failed ({result.returncode}): {' '.join(cmd)}\n")
        if result.stdout:
            sys.stderr.write(result.stdout)
        if result.stderr:
            sys.stderr.write(result.stderr)
        sys.exit(result.returncode)


def render_master_png(input_path: Path, master_png: Path) -> None:
    env = os.environ.copy()
    env["ICON_INPUT_PATH"] = str(input_path)
    env["ICON_OUTPUT_PATH"] = str(master_png)
    run_checked(["swift", "-"], input_text=SWIFT_RENDER_SOURCE, env=env)


def pack_ico(frames: list[tuple[int, bytes]], output_path: Path) -> None:
    """Pack PNG frames into a standard Windows ICO container."""
    count = len(frames)
    # 6-byte ICONDIR header: reserved (0), type (1 = ICO), image count
    header = struct.pack("<HHH", 0, 1, count)
    offset = 6 + 16 * count
    entries: list[bytes] = []
    payloads: list[bytes] = []

    for size, png_bytes in frames:
        dim_byte = 0 if size >= 256 else size
        entry = struct.pack(
            "<BBBBHHII",
            dim_byte,  # width (0 means 256)
            dim_byte,  # height (0 means 256)
            0,         # color palette count
            0,         # reserved
            1,         # color planes
            32,        # bits per pixel
            len(png_bytes),
            offset,
        )
        entries.append(entry)
        payloads.append(png_bytes)
        offset += len(png_bytes)

    output_path.parent.mkdir(parents=True, exist_ok=True)
    output_path.write_bytes(header + b"".join(entries) + b"".join(payloads))


def build_ico(input_path: Path, output_path: Path) -> None:
    if not input_path.is_file():
        sys.stderr.write(f"Error: Input image not found: {input_path}\n")
        sys.exit(1)

    for tool in ("swift", "sips"):
        if shutil.which(tool) is None:
            sys.stderr.write(f"Error: Required macOS tool '{tool}' not found in PATH.\n")
            sys.exit(1)

    with tempfile.TemporaryDirectory(prefix="catchmoon-ico-") as tmp:
        tmp_dir = Path(tmp)
        master_png = tmp_dir / "icon_256.png"
        render_master_png(input_path, master_png)

        frames: list[tuple[int, bytes]] = []
        for size in ICO_SIZES:
            if size == 256:
                frame_path = master_png
            else:
                frame_path = tmp_dir / f"icon_{size}.png"
                run_checked(
                    [
                        "sips",
                        "-z",
                        str(size),
                        str(size),
                        str(master_png),
                        "--out",
                        str(frame_path),
                    ]
                )
            frames.append((size, frame_path.read_bytes()))

        pack_ico(frames, output_path)


def main() -> None:
    repo_root = Path(__file__).resolve().parents[2]
    default_input = repo_root / "public" / "touch-icon.png"
    default_output = repo_root / "windows" / "Resources" / "AppIcon.ico"

    parser = argparse.ArgumentParser(
        description="Generate Windows multi-size AppIcon.ico for CatchMoon_Study."
    )
    parser.add_argument(
        "input",
        nargs="?",
        type=Path,
        default=default_input,
        help=f"Source PNG image (default: {default_input})",
    )
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=default_output,
        help=f"Output .ico path (default: {default_output})",
    )
    args = parser.parse_args()

    resolved_output = args.output.resolve()
    build_ico(args.input.resolve(), resolved_output)
    size_bytes = resolved_output.stat().st_size
    print(f"Generated {resolved_output} ({size_bytes:,} bytes, {len(ICO_SIZES)} icons)")


if __name__ == "__main__":
    main()
