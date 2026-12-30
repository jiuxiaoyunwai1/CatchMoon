#!/usr/bin/env python3
"""Generate opaque 1024x1024 iOS/iPadOS AppIcon PNG for CatchMoon的自习室.

Uses only Python 3 standard library plus macOS built-in `swift -` with
CoreGraphics/ImageIO (zero pip dependencies). Composites `public/touch-icon.png`
centered with ~4% breathing inset over a warm cream paper background (#FBF7F1)
with NO alpha channel (fully opaque RGB), as required by iOS/iPadOS App Store
and Asset Catalog validation.
"""

from __future__ import annotations

import argparse
import os
import shutil
import subprocess
import sys
from pathlib import Path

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

// noneSkipLast produces an opaque RGBX bitmap whose resulting CGImage encodes
// as an opaque 24-bit RGB PNG (no alpha channel) for iOS/iPadOS AppIcon.
let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue)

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

// Warm cream paper background (#FBF7F1)
let creamColor = CGColor(
    colorSpace: colorSpace,
    components: [251.0 / 255.0, 247.0 / 255.0, 241.0 / 255.0, 1.0]
)!
ctx.setFillColor(creamColor)
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

// Subtle ~4% breathing padding so the circular sketch portrait sits centered
// comfortably inside the system-applied iPadOS/iOS squircle mask.
let inset: CGFloat = round(size * 0.04) // 41 px on each side -> 942x942 inner box
let targetRect = CGRect(
    x: inset,
    y: inset,
    width: size - inset * 2.0,
    height: size - inset * 2.0
)

let srcW = CGFloat(sourceImage.width)
let srcH = CGFloat(sourceImage.height)
let scale = min(targetRect.width / srcW, targetRect.height / srcH)
let drawW = srcW * scale
let drawH = srcH * scale
let drawRect = CGRect(
    x: targetRect.midX - drawW * 0.5,
    y: targetRect.midY - drawH * 0.5,
    width: drawW,
    height: drawH
)

// Soft circular edge fade (radius 46% -> 50% of draw box) so the source image's
// square paper edges melt seamlessly into the #FBF7F1 canvas with zero seam,
// while preserving 100% of the hand-drawn circular sketch portrait.
let graySpace = CGColorSpaceCreateDeviceGray()
if let maskCtx = CGContext(
    data: nil,
    width: canvasSize,
    height: canvasSize,
    bitsPerComponent: 8,
    bytesPerRow: canvasSize,
    space: graySpace,
    bitmapInfo: CGImageAlphaInfo.none.rawValue
) {
    // CGContext.clip(to:mask:) for an opaque grayscale image mask treats
    // white (1.0) as opaque/visible and black (0.0) as transparent/masked out.
    maskCtx.setFillColor(gray: 0.0, alpha: 1.0)
    maskCtx.fill(CGRect(x: 0, y: 0, width: size, height: size))

    let center = CGPoint(x: drawRect.midX, y: drawRect.midY)
    let innerRadius = min(drawW, drawH) * 0.455
    let outerRadius = min(drawW, drawH) * 0.495
    let colors: [CGColor] = [
        CGColor(gray: 1.0, alpha: 1.0),
        CGColor(gray: 0.0, alpha: 1.0),
    ]
    if let gradient = CGGradient(
        colorsSpace: graySpace,
        colors: colors as CFArray,
        locations: [0.0, 1.0]
    ) {
        maskCtx.drawRadialGradient(
            gradient,
            startCenter: center,
            startRadius: innerRadius,
            endCenter: center,
            endRadius: outerRadius,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
    }

    if let maskImage = maskCtx.makeImage() {
        ctx.saveGState()
        ctx.clip(to: CGRect(x: 0, y: 0, width: size, height: size), mask: maskImage)
        ctx.draw(sourceImage, in: drawRect)
        ctx.restoreGState()
    } else {
        ctx.draw(sourceImage, in: drawRect)
    }
} else {
    ctx.draw(sourceImage, in: drawRect)
}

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


def render_ios_icon(input_path: Path, output_path: Path) -> None:
    if not input_path.is_file():
        sys.stderr.write(f"Error: Input image not found: {input_path}\n")
        sys.exit(1)

    if shutil.which("swift") is None:
        sys.stderr.write("Error: Required macOS tool 'swift' not found in PATH.\n")
        sys.exit(1)

    output_path.parent.mkdir(parents=True, exist_ok=True)

    env = os.environ.copy()
    env["ICON_INPUT_PATH"] = str(input_path)
    env["ICON_OUTPUT_PATH"] = str(output_path)

    result = subprocess.run(
        ["swift", "-"],
        input=SWIFT_RENDER_SOURCE,
        text=True,
        capture_output=True,
        env=env,
    )
    if result.returncode != 0:
        sys.stderr.write(f"Swift CoreGraphics render failed ({result.returncode})\n")
        if result.stdout:
            sys.stderr.write(result.stdout)
        if result.stderr:
            sys.stderr.write(result.stderr)
        sys.exit(result.returncode)


def main() -> None:
    repo_root = Path(__file__).resolve().parents[2]
    default_input = repo_root / "public" / "touch-icon.png"
    default_output = (
        repo_root
        / "ios"
        / "Resources"
        / "Assets.xcassets"
        / "AppIcon.appiconset"
        / "AppIcon-1024.png"
    )

    parser = argparse.ArgumentParser(
        description="Generate opaque 1024x1024 iOS/iPadOS AppIcon PNG for CatchMoon的自习室."
    )
    parser.add_argument(
        "input",
        nargs="?",
        type=Path,
        default=default_input,
        help="Source PNG image (default: public/touch-icon.png)",
    )
    parser.add_argument(
        "-o",
        "--output",
        type=Path,
        default=default_output,
        help="Output 1024x1024 PNG path (default: ios/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png)",
    )
    args = parser.parse_args()

    input_path = args.input.resolve()
    output_path = args.output.resolve()
    render_ios_icon(input_path, output_path)
    size_bytes = output_path.stat().st_size
    print(f"Generated {output_path} ({size_bytes:,} bytes)")


if __name__ == "__main__":
    main()
