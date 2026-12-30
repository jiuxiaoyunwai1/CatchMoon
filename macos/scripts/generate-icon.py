#!/usr/bin/env python3
"""Generate macOS AppIcon.icns for CatchMoon的自习室 using built-in macOS tools only.

Uses CoreGraphics (via an inline Swift script executed by `swift -`) to render a
1024x1024 Big Sur / Sequoia HIG-proportioned rounded-tile icon with a soft drop
shadow, warm cream paper background (#fbf7f1), and delicate inner stroke
(#e1cec2 @ 65%), then builds all 10 required Apple icon sizes via `sips` and
packs `AppIcon.icns` via `iconutil`.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

ICON_SIZES: list[tuple[str, int]] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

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

let canvasSize: Int = 1024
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

// Apple HIG macOS icon proportions: 1024 canvas, ~100px inset -> 824x824 tile, ~185px corner radius
let inset: CGFloat = 100.0
let tileRect = CGRect(x: inset, y: inset, width: size - inset * 2.0, height: size - inset * 2.0)
let cornerRadius: CGFloat = 185.0

// Build a continuous-corner (squircle-like) path approximating macOS Big Sur / Sequoia icon curvature.
// Uses smooth cubic Bezier transitions slightly extended beyond the circular arc tangent points.
func makeContinuousRoundedRectPath(_ rect: CGRect, radius r: CGFloat) -> CGPath {
    let path = CGMutablePath()
    let minX = rect.minX
    let maxX = rect.maxX
    let minY = rect.minY
    let maxY = rect.maxY

    // Extension factor for continuous curvature (G2-like smooth transition into straight edges)
    let k = min(r * 1.28, min(rect.width, rect.height) * 0.5)
    let c1 = r * 0.52
    let c2 = r * 0.14

    // Start on bottom edge near bottom-right corner
    path.move(to: CGPoint(x: maxX - k, y: minY))

    // Bottom-right corner
    path.addCurve(
        to: CGPoint(x: maxX, y: minY + k),
        control1: CGPoint(x: maxX - c1, y: minY + c2 * 0.25),
        control2: CGPoint(x: maxX - c2 * 0.25, y: minY + c1)
    )

    // Right edge
    path.addLine(to: CGPoint(x: maxX, y: maxY - k))

    // Top-right corner
    path.addCurve(
        to: CGPoint(x: maxX - k, y: maxY),
        control1: CGPoint(x: maxX - c2 * 0.25, y: maxY - c1),
        control2: CGPoint(x: maxX - c1, y: maxY - c2 * 0.25)
    )

    // Top edge
    path.addLine(to: CGPoint(x: minX + k, y: maxY))

    // Top-left corner
    path.addCurve(
        to: CGPoint(x: minX, y: maxY - k),
        control1: CGPoint(x: minX + c1, y: maxY - c2 * 0.25),
        control2: CGPoint(x: minX + c2 * 0.25, y: maxY - c1)
    )

    // Left edge
    path.addLine(to: CGPoint(x: minX, y: minY + k))

    // Bottom-left corner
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
    components: [45.0 / 255.0, 32.0 / 255.0, 24.0 / 255.0, 0.24]
)!

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 28, color: shadowColor)
ctx.setFillColor(creamColor)
ctx.addPath(tilePath)
ctx.fillPath()
ctx.restoreGState()

// Clip to the rounded tile and draw the artwork over the warm paper fill
ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()

ctx.setFillColor(creamColor)
ctx.fill(tileRect)

// Aspect-fill source image centered inside the tile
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

// Delicate 1.5px warm inner stroke (#e1cec2 @ 65% opacity)
// Drawn inside the clip at 3.0px width so the interior half renders cleanly at 1.5px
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


def build_icns(input_path: Path, output_path: Path, preview_path: Path | None = None) -> None:
    if not input_path.is_file():
        sys.stderr.write(f"Error: Input image not found: {input_path}\n")
        sys.exit(1)

    for tool in ("swift", "sips", "iconutil"):
        if shutil.which(tool) is None:
            sys.stderr.write(f"Error: Required macOS tool '{tool}' not found in PATH.\n")
            sys.exit(1)

    output_path.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory(prefix="catchmoon-icon-") as tmp:
        tmp_dir = Path(tmp)
        master_png = tmp_dir / "master_1024.png"
        iconset_dir = tmp_dir / "AppIcon.iconset"
        iconset_dir.mkdir(parents=True, exist_ok=True)

        render_master_png(input_path, master_png)

        if preview_path is not None:
            preview_path.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(master_png, preview_path)

        for filename, px in ICON_SIZES:
            target = iconset_dir / filename
            if px == 1024:
                shutil.copy2(master_png, target)
            else:
                run_checked(
                    [
                        "sips",
                        "-z",
                        str(px),
                        str(px),
                        str(master_png),
                        "--out",
                        str(target),
                    ]
                )

        run_checked(["iconutil", "-c", "icns", str(iconset_dir), "-o", str(output_path)])


def main() -> None:
    repo_root = Path(__file__).resolve().parents[2]
    default_input = repo_root / "public" / "touch-icon.png"
    default_output = repo_root / "macos" / "Resources" / "AppIcon.icns"

    parser = argparse.ArgumentParser(
        description="Generate macOS AppIcon.icns for CatchMoon的自习室."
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
        help=f"Output .icns path (default: {default_output})",
    )
    parser.add_argument(
        "--preview",
        type=Path,
        default=None,
        help="Optional path to also save the rendered 1024x1024 master PNG.",
    )
    args = parser.parse_args()

    build_icns(args.input.resolve(), args.output.resolve(), args.preview.resolve() if args.preview else None)
    size_bytes = args.output.resolve().stat().st_size
    print(f"Generated {args.output.resolve()} ({size_bytes:,} bytes)")


if __name__ == "__main__":
    main()
