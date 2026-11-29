#!/usr/bin/env python3
"""Compare optimized Swift eraser geometry with the Git baseline on the current host."""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
SOURCE = "ScreenScribble/Canvas/StrokeModel.swift"


def geometry(source, name):
    # Extract the production math and omit the CGPath-only renderer for Linux.
    start = source.index("enum StrokeGeometry")
    end = source.index("/// Incremental O(1) path builder", start)
    geometry = source[start:end].replace("enum StrokeGeometry", f"enum {name}", 1)
    path_start = geometry.index("    static func buildSmoothedPath")
    path_end = geometry.index("    /// Checks whether a point", path_start)
    return geometry[:path_start] + geometry[path_end:]


baseline_ref = sys.argv[1] if len(sys.argv) > 1 else "origin/main"
baseline = subprocess.check_output(
    ["git", "show", f"{baseline_ref}:{SOURCE}"], cwd=ROOT, text=True
)
updated = (ROOT / SOURCE).read_text()
driver = """
typealias Sweep = ([CGPoint], CGRect, CGFloat, CGPoint, CGPoint, CGFloat) -> Bool
let old: Sweep = Baseline.hitsPolylineAlongSegment
let new: Sweep = Candidate.hitsPolylineAlongSegment
let points = [CGPoint(x: 0, y: 0)] + (0..<255).map { CGPoint(x: $0 * 4, y: 170) }
let bounds = Candidate.boundingBox(for: points, lineWidth: 3)

func time(_ sweep: Sweep, start: CGPoint, length: CGFloat, count: Int) -> Double {
    let clock = ContinuousClock()
    let beginning = clock.now
    var hits = 0
    for i in 0..<count {
        let x = start.x + CGFloat(i % 31) / 4
        let from = CGPoint(x: x, y: start.y)
        let to = CGPoint(x: x + length, y: start.y)
        if sweep(points, bounds, 3, from, to, 14) { hits += 1 }
    }
    let elapsed = (clock.now - beginning).components
    precondition(hits == (start.y == 170 ? count : 0))
    return (Double(elapsed.seconds) * 1e9 + Double(elapsed.attoseconds) / 1e9) / Double(count)
}

for (label, start, length, count) in [
    ("short hit", CGPoint(x: 200, y: 170), CGFloat(8), 100_000),
    ("short miss inside stroke bounds", CGPoint(x: 200, y: 100), CGFloat(8), 100_000),
    ("long miss inside stroke bounds", CGPoint(x: 50, y: 100), CGFloat(870), 10_000),
] {
    var baseline: [Double] = []
    var candidate: [Double] = []
    for _ in 0..<5 {
        baseline.append(time(old, start: start, length: length, count: count))
        candidate.append(time(new, start: start, length: length, count: count))
    }
    let a = baseline.sorted()[2]
    let b = candidate.sorted()[2]
    print(String(format: "%@: %.1f → %.1f ns/query (%.2fx)", label, a, b, a / b))
}

let dot = [CGPoint(x: 1.75, y: 10)]
let dotBounds = Candidate.boundingBox(for: dot, lineWidth: 2)
let end = CGPoint(x: 14, y: 0)
precondition(!old(dot, dotBounds, 2, .zero, end, 9))
precondition(new(dot, dotBounds, 2, .zero, end, 9))
precondition(!new(dot, dotBounds, 2, .zero, end, 8.9))
print("Confirmed the baseline skips a tangent that the exact sweep catches.")
"""
with TemporaryDirectory(prefix="screenscribble-eraser-") as directory:
    root = Path(directory)
    source = root / "main.swift"
    source.write_text(
        "import Foundation\n" + geometry(baseline, "Baseline") + geometry(updated, "Candidate") + driver
    )
    binary = root / "bench"
    subprocess.run(
        [os.getenv("SWIFTC", "swiftc"), "-O", "-module-cache-path", str(root / "cache"),
         str(source), "-o", str(binary)], check=True
    )
    subprocess.run([str(binary)], check=True)
