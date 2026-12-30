#!/usr/bin/env python3
"""Draws icon.svg: a drop of nano blood. Its cells are hexagons, its heart is a wheel of seven nodes
with a spark in the middle. Run by `task icon`."""
import math, random, sys

random.seed(7)
CX, CY, R = 512, 602, 236
DROP = "M512 176 C 562 284 748 440 748 602 A 236 236 0 0 1 276 602 C 276 440 462 284 512 176 Z"


def inside(x, y, margin=0):
    if y >= CY:
        return math.hypot(x - CX, y - CY) < R - margin
    if y < 176 + margin:
        return False
    t = (y - 176) / (CY - 176)  # half the width of the drop at this height, near enough
    return abs(x - CX) < R * (t ** 0.86) * (1.06 - 0.06 * t) - margin


def hexagon(x, y, r):
    return "M" + " L".join(f"{x + r * math.cos(math.radians(60 * i + 30)):.1f} {y + r * math.sin(math.radians(60 * i + 30)):.1f}" for i in range(6)) + " Z"


def mix(a, b, t):
    return "#" + "".join(f"{round(int(a[i:i + 2], 16) * (1 - t) + int(b[i:i + 2], 16) * t):02x}" for i in (1, 3, 5))


cells = []
s = 25
for row in range(-1, 24):
    for col in range(-1, 24):
        x = 212 + col * s * math.sqrt(3) + (row % 2) * s * math.sqrt(3) / 2
        y = 170 + row * s * 1.5
        d = math.hypot(x - CX, y - CY)
        if not inside(x, y, 20) or d < 142:
            continue
        t = min(max((y - 200) / 620, 0), 1)
        color = mix("#7df9ff", "#c04bff", min(t * 1.7, 1)) if t < 0.6 else mix("#c04bff", "#ff3fd8", (t - 0.6) / 0.4)
        lit = random.random()
        cells.append(f'<path d="{hexagon(x, y, s - 4)}" fill="{color}" fill-opacity="{0.10 + 0.55 * lit ** 3:.2f}" stroke="{color}" stroke-opacity="0.65" stroke-width="2.5"/>')

# Bits that leave the drop, upward left and right.
bits = []
for x, y, r, c in [(318, 392, 11, "#7df9ff"), (268, 452, 8, "#a56bff"), (292, 330, 6, "#7df9ff"), (222, 520, 6, "#c04bff"),
                   (716, 380, 10, "#a56bff"), (764, 446, 7, "#ff3fd8"), (742, 316, 6, "#7df9ff"), (806, 528, 6, "#ff3fd8")]:
    bits.append(f'<path d="{hexagon(x, y, r)}" fill="{c}"/>')

W = 108
points = [(CX + W * math.sin(2 * math.pi * i / 7), CY - W * math.cos(2 * math.pi * i / 7)) for i in range(7)]
rim = "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in points) + " Z"
spokes = " ".join(f"M{CX} {CY} L{x:.1f} {y:.1f}" for x, y in points)
web = " ".join(f"M{points[i][0]:.1f} {points[i][1]:.1f} L{points[(i + 2) % 7][0]:.1f} {points[(i + 2) % 7][1]:.1f}" for i in range(7))
nodes = "".join(f'<circle cx="{x:.1f}" cy="{y:.1f}" r="19" fill="#150a2e" stroke="#e9d5ff" stroke-width="8"/><circle cx="{x:.1f}" cy="{y:.1f}" r="7" fill="#7df9ff"/>' for x, y in points)
A, B = 72, 15
spark = f"M{CX} {CY - A} Q {CX + B} {CY - B} {CX + A} {CY} Q {CX + B} {CY + B} {CX} {CY + A} Q {CX - B} {CY + B} {CX - A} {CY} Q {CX - B} {CY - B} {CX} {CY - A} Z"

traces = []
for path, x, y in [("M100 690 H188 L236 738 V806", 236, 806), ("M100 610 H176", 176, 610), ("M924 690 H836 L788 738 V806", 788, 806),
                   ("M924 610 H848", 848, 610), ("M300 924 V880 L348 832", 348, 832), ("M724 924 V880 L676 832", 676, 832),
                   ("M230 100 V196 L190 236 V300", 190, 300), ("M794 100 V196 L834 236 V300", 834, 300)]:
    traces.append(f'<path d="{path}"/><circle cx="{x}" cy="{y}" r="9" fill="#0b0618"/>')

nl = "\n    "
sys.stdout.write(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
  <defs>
    <linearGradient id="plate" x1="0" y1="0" x2="0.4" y2="1"><stop offset="0" stop-color="#3b1a78"/><stop offset="0.5" stop-color="#170a35"/><stop offset="1" stop-color="#07030f"/></linearGradient>
    <radialGradient id="glow" cx="0.5" cy="0.6" r="0.55"><stop offset="0" stop-color="#a020ff" stop-opacity="0.75"/><stop offset="0.5" stop-color="#7a1bff" stop-opacity="0.25"/><stop offset="1" stop-color="#7a1bff" stop-opacity="0"/></radialGradient>
    <linearGradient id="neon" x1="0" y1="0" x2="0.35" y2="1"><stop offset="0" stop-color="#8ffcff"/><stop offset="0.45" stop-color="#a35bff"/><stop offset="1" stop-color="#ff3fd8"/></linearGradient>
    <linearGradient id="body" x1="0" y1="0" x2="0.2" y2="1"><stop offset="0" stop-color="#5b2bd6" stop-opacity="0.85"/><stop offset="0.55" stop-color="#3a0f8f" stop-opacity="0.9"/><stop offset="1" stop-color="#6d0f86" stop-opacity="0.95"/></linearGradient>
    <radialGradient id="heart"><stop offset="0" stop-color="#12062b"/><stop offset="0.8" stop-color="#1b0a40" stop-opacity="0.92"/><stop offset="1" stop-color="#1b0a40" stop-opacity="0"/></radialGradient>
    <linearGradient id="edge" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#8ffcff" stop-opacity="0.75"/><stop offset="0.45" stop-color="#a35bff" stop-opacity="0.2"/><stop offset="1" stop-color="#ff3fd8" stop-opacity="0.75"/></linearGradient>
    <filter id="wide" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="30"/></filter>
    <filter id="near" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="10"/></filter>
    <clipPath id="clip"><rect x="100" y="100" width="824" height="824" rx="186"/></clipPath>
  </defs>
  <rect x="100" y="114" width="824" height="824" rx="186" fill="#000" opacity="0.4" filter="url(#near)"/>
  <rect x="100" y="100" width="824" height="824" rx="186" fill="url(#plate)"/>
  <g clip-path="url(#clip)">
    <rect x="100" y="100" width="824" height="824" fill="url(#glow)"/>
    <g stroke="#b388ff" stroke-opacity="0.45" stroke-width="5" fill="none">{nl}{nl.join(traces)}
    </g>
  </g>
  <rect x="103" y="103" width="818" height="818" rx="183" fill="none" stroke="url(#edge)" stroke-width="6"/>
  <path d="{DROP}" fill="none" stroke="url(#neon)" stroke-width="40" opacity="0.8" filter="url(#wide)"/>
  <path d="{DROP}" fill="url(#body)"/>
  <g>{nl}{nl.join(cells)}
  </g>
  <circle cx="{CX}" cy="{CY}" r="176" fill="url(#heart)"/>
  <path d="{DROP}" fill="none" stroke="url(#neon)" stroke-width="14" stroke-linejoin="round"/>
  <path d="{DROP}" fill="none" stroke="#fff" stroke-opacity="0.55" stroke-width="3" stroke-linejoin="round"/>
  <g>{nl}{nl.join(bits)}
  </g>
  <path d="{web}" stroke="#7df9ff" stroke-opacity="0.35" stroke-width="4" fill="none"/>
  <path d="{rim} {spokes}" stroke="#c04bff" stroke-width="22" opacity="0.8" fill="none" filter="url(#near)"/>
  <path d="{rim} {spokes}" stroke="#e9d5ff" stroke-width="10" fill="none" stroke-linejoin="round"/>
  {nodes}
  <path d="{spark}" fill="#ff5fe0" filter="url(#near)"/>
  <path d="{spark}" fill="#fff" stroke="#1b0a40" stroke-width="6" stroke-linejoin="round" paint-order="stroke"/>
</svg>
''')
