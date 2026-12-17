"""Render a build script's exported parts (PART| lines from check.sh) to PNGs.

Usage: python3 render_layout.py parts.txt out_dir
Writes top.png (top-down map) and view_*.png (flat-shaded perspective views).
Cylinders and balls are drawn as their bounding boxes; it is a layout check, not a final render.
"""
import math
import os
import sys

import numpy as np
import matplotlib

matplotlib.use("Agg")
import matplotlib.pyplot as plt
from matplotlib.collections import PolyCollection


def load(path):
    parts = []
    for line in open(path, encoding="utf-8"):
        if not line.startswith("PART|"):
            continue
        f = line.rstrip("\n").split("|")
        name, cls, shape = f[1], f[2], f[3]
        size = np.array(list(map(float, f[4:7])))
        pos = np.array(list(map(float, f[7:10])))
        rot = np.array(list(map(float, f[10:19]))).reshape(3, 3)
        color = np.array(list(map(float, f[19:22])))
        transp = float(f[22])
        material = f[23]
        parts.append(dict(name=name, cls=cls, shape=shape, size=size, pos=pos, rot=rot, color=color, transp=transp, material=material))
    return parts


CORNERS = np.array([[x, y, z] for x in (-0.5, 0.5) for y in (-0.5, 0.5) for z in (-0.5, 0.5)])
FACES = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]


def wedge_points(p):
    # Roblox WedgePart: bottom full, back (+Z) edge full height, front (-Z) edge at the bottom.
    s = p["size"]
    local = np.array([
        [-0.5, -0.5, -0.5], [0.5, -0.5, -0.5], [-0.5, -0.5, 0.5], [0.5, -0.5, 0.5],
        [-0.5, 0.5, 0.5], [0.5, 0.5, 0.5],
    ]) * s
    faces = [(0, 1, 3, 2), (2, 3, 5, 4), (0, 2, 4), (1, 5, 3), (0, 4, 5, 1)]
    return local, faces


def world_geometry(p):
    if p["cls"] == "WedgePart":
        local, faces = wedge_points(p)
    else:
        local, faces = CORNERS * p["size"], FACES
    pts = local @ p["rot"].T + p["pos"]
    return pts, faces


def top_view(parts, out):
    fig, ax = plt.subplots(figsize=(14, 18), dpi=110)
    ax.set_facecolor((0.15, 0.12, 0.12))
    polys, cols = [], []
    order = sorted(parts, key=lambda p: (world_geometry(p)[0][:, 1].max()))
    for p in order:
        if p["transp"] >= 0.99 or p["name"].split(".")[-1].startswith("Desert_"):
            continue
        pts, faces = world_geometry(p)
        xz = pts[:, [0, 2]]
        # convex hull of the projected footprint
        hull = convex_hull(xz)
        polys.append(hull)
        shade = 0.55 + 0.45 * min(1.0, max(0.0, (pts[:, 1].max() + 60) / 160))
        cols.append(np.clip(p["color"] * shade, 0, 1))
    ax.add_collection(PolyCollection(polys, facecolors=cols, edgecolors=(0, 0, 0, 0.15), linewidths=0.2))
    for p in parts:
        n = p["name"]
        if n.endswith(".Structure.Foundation"):
            plot = n.split(".")[-3]
            ax.text(p["pos"][0], p["pos"][2], plot.replace("_", " "), ha="center", va="center", fontsize=11, color="black", weight="bold")
    labels = {"SpawnLocation": "SPAWN", "CleaningTable.Tabletop": "CLEANING", "ShovelShop.Deck": "SHOP", "DigPit.Bedrock": "DIG PIT"}
    for p in parts:
        for key, text in labels.items():
            if p["name"].endswith(key):
                ax.text(p["pos"][0], p["pos"][2] - 10, text, ha="center", fontsize=10, color="white", weight="bold")
    ax.set_xlim(-260, 260)
    ax.set_ylim(320, -330)  # north (-Z) at the top
    ax.set_aspect("equal")
    ax.set_title("Moley Museum - top view (north up, studs)")
    ax.grid(color=(1, 1, 1, 0.08))
    fig.tight_layout()
    fig.savefig(out)
    plt.close(fig)


def convex_hull(pts):
    pts = sorted(set(map(tuple, np.round(pts, 4))))
    if len(pts) <= 2:
        return np.array(pts)

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in pts:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(pts):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return np.array(lower[:-1] + upper[:-1])


def perspective(parts, out, eye, target, fov=60, size=(16, 9), title=""):
    eye, target = np.array(eye, float), np.array(target, float)
    fwd = target - eye
    fwd /= np.linalg.norm(fwd)
    right = np.cross(fwd, [0, 1, 0])
    right /= np.linalg.norm(right)
    up = np.cross(right, fwd)
    f = 1 / math.tan(math.radians(fov) / 2)
    sun = np.array([-0.55, 0.45, 0.7])
    sun /= np.linalg.norm(sun)
    polys, cols, depths = [], [], []
    for p in parts:
        if p["transp"] >= 0.99:
            continue
        pts, faces = world_geometry(p)
        rel = pts - eye
        cam = np.stack([rel @ right, rel @ up, rel @ fwd], axis=1)
        center = pts.mean(axis=0)
        for face in faces:
            fc = cam[list(face)]
            if (fc[:, 2] < 1).any():
                continue
            wp = pts[list(face)]
            normal = np.cross(wp[1] - wp[0], wp[2] - wp[0])
            nl = np.linalg.norm(normal)
            if nl < 1e-9:
                continue
            normal /= nl
            if np.dot(normal, wp.mean(axis=0) - center) < 0:
                normal = -normal
            if np.dot(normal, eye - wp.mean(axis=0)) <= 0:
                continue  # back face
            proj = fc[:, :2] * f / fc[:, 2:3]
            lam = 0.45 + 0.55 * max(0.0, float(np.dot(normal, sun)))
            col = p["color"] * lam
            if p["material"] == "Neon":
                col = p["color"] * 1.15
            col = np.clip(col * np.array([1.08, 0.98, 0.9]), 0, 1)
            alpha = 1 - p["transp"]
            polys.append(proj)
            cols.append((*col, alpha))
            depths.append(np.linalg.norm(wp.mean(axis=0) - eye))
    order = np.argsort(depths)[::-1]
    fig = plt.figure(figsize=size, dpi=100)
    ax = fig.add_axes([0, 0, 1, 1])
    aspect = size[0] / size[1]
    # warm sunset sky gradient
    grad = np.linspace(0, 1, 256)[:, None]
    sky = np.concatenate([np.interp(grad, [0, 1], [1.0, 0.45]), np.interp(grad, [0, 1], [0.72, 0.35]), np.interp(grad, [0, 1], [0.55, 0.55])], axis=1)
    ax.imshow(sky[:, None, :].repeat(2, axis=1), extent=[-aspect, aspect, -1, 1], aspect="auto", origin="lower")
    ax.add_collection(PolyCollection([polys[i] for i in order], facecolors=[cols[i] for i in order], edgecolors=(0, 0, 0, 0.12), linewidths=0.3))
    ax.set_xlim(-aspect, aspect)
    ax.set_ylim(-1, 1)
    ax.axis("off")
    if title:
        ax.text(-aspect + 0.03, 0.92, title, color="white", fontsize=14, weight="bold")
    fig.savefig(out)
    plt.close(fig)


def main():
    parts = load(sys.argv[1])
    out = sys.argv[2]
    os.makedirs(out, exist_ok=True)
    top_view(parts, os.path.join(out, "top.png"))
    views = {
        "overview": ((0, 170, 330), (0, 0, -60), 60, "Overview from the canyon gate"),
        "spawn": ((0, 7, 12), (0, 2, -100), 70, "Spawn point view"),
        "pit": ((40, 45, -80), (0, -15, -150), 60, "Dig pit"),
        "plot": ((-55, 22, 10), (-120, 4, 10), 70, "Museum plot 2"),
        "shops": ((0, 18, -55), (0, 4, -100), 75, "Cleaning table and shovel shop"),
    }
    for name, (eye, target, fov, title) in views.items():
        perspective(parts, os.path.join(out, f"view_{name}.png"), eye, target, fov, title=title)
    print("rendered", len(parts), "parts to", out)


if __name__ == "__main__":
    main()
