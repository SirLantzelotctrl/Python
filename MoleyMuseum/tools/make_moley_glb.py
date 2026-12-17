"""Build Moley as a game-ready GLB with baked colors.

Moley is made of smooth ellipsoids, a helmet dome and a few cylinders,
matching the shapes in MoleyRig.luau. All colors live in one small
palette texture: each color is a vertical strip that gets darker toward
the bottom, so every part has soft baked shading with no extra lights.

The file holds four meshes, so the game can recolor parts for skins:
  Body      the fur ball
  Details   belly, muzzle, eyes, nose, paws, claws, feet, tail
  Helmet    dome, brim, dent and lamp mount
  Headlamp  the lamp lens (the game turns it Neon and adds a SpotLight)

Units are studs at scale 1: feet at y=0, top of the helmet at about 4.65,
and the face looks toward -Z (the Roblox LookVector).

Usage: python3 make_moley_glb.py OUT.glb [--preview OUT.png]
"""

from __future__ import annotations

import json
import math
import struct
import sys
import zlib

import numpy as np

# ---------------------------------------------------------------- palette

COLORS = {
    "fur": (122, 84, 62),
    "belly": (236, 206, 170),
    "pink": (246, 150, 170),
    "cheek": (240, 150, 150),
    "claw": (250, 236, 220),
    "eye": (30, 24, 26),
    "shine": (255, 255, 255),
    "helmet": (250, 196, 46),
    "dent": (214, 160, 28),
    "metal": (70, 70, 76),
    "lamp": (255, 244, 196),
}
NAMES = list(COLORS)
TEX_W, TEX_H = 64, 64
STRIP = TEX_W // 16  # 4 px wide strips, room for 16 colors


def palette_png() -> bytes:
    img = np.zeros((TEX_H, TEX_W, 3), dtype=np.uint8)
    for i, name in enumerate(NAMES):
        base = np.array(COLORS[name], dtype=np.float64)
        flat = name in ("eye", "shine", "lamp")
        for row in range(TEX_H):
            t = 1.0 - row / (TEX_H - 1)  # 1 at the top of the image
            shade = 1.0 if flat else 0.8 + 0.25 * t
            img[row, i * STRIP:(i + 1) * STRIP] = np.clip(base * shade, 0, 255)
    raw = b"".join(b"\x00" + img[r].tobytes() for r in range(TEX_H))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", TEX_W, TEX_H, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))


def u_of(color: str) -> float:
    return (NAMES.index(color) * STRIP + STRIP / 2) / TEX_W


# ---------------------------------------------------------------- shapes

def rot_z(deg: float) -> np.ndarray:
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]], dtype=np.float64)


def orient(p: np.ndarray, n: np.ndarray, t: np.ndarray) -> np.ndarray:
    """Wind every triangle counter-clockwise seen from the side its vertex normals point to."""
    t = t.copy()
    v0, v1, v2 = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
    face_n = np.cross(v1 - v0, v2 - v0)
    want = n[t[:, 0]] + n[t[:, 1]] + n[t[:, 2]]
    flip = np.einsum("ij,ij->i", face_n, want) < 0
    t[flip] = t[flip][:, [0, 2, 1]]
    keep = np.linalg.norm(face_n, axis=1) > 1e-12  # drop the zero-area triangles at the poles
    return t[keep]


def align_y(normal) -> np.ndarray:
    """Rotation that turns +Y onto `normal`."""
    y = np.array(normal, dtype=np.float64)
    y /= np.linalg.norm(y)
    x = np.cross((0.0, 0.0, 1.0), y)
    if np.linalg.norm(x) < 1e-6:
        x = np.array((1.0, 0.0, 0.0))
    x /= np.linalg.norm(x)
    z = np.cross(x, y)
    return np.stack([x, y, z], axis=1)


class Mesh:
    def __init__(self) -> None:
        self.pos: list[np.ndarray] = []
        self.nrm: list[np.ndarray] = []
        self.uv: list[np.ndarray] = []
        self.idx: list[np.ndarray] = []
        self.count = 0

    def add(self, p: np.ndarray, n: np.ndarray, color: str, tris: np.ndarray, shade_y: tuple[float, float]) -> None:
        lo, hi = shade_y
        t = np.clip((p[:, 1] - lo) / max(hi - lo, 1e-6), 0, 1)
        v = 1.0 - (0.06 + 0.88 * t)  # image row: top of the part reads the light end
        uv = np.stack([np.full(len(p), u_of(color)), v], axis=1)
        tris = orient(p, n, tris)
        self.pos.append(p)
        self.nrm.append(n / np.linalg.norm(n, axis=1, keepdims=True))
        self.uv.append(uv)
        self.idx.append(tris + self.count)
        self.count += len(p)

    def arrays(self):
        return (np.concatenate(self.pos).astype(np.float32), np.concatenate(self.nrm).astype(np.float32),
                np.concatenate(self.uv).astype(np.float32), np.concatenate(self.idx).astype(np.uint32))


def grid_tris(rows: int, cols: int) -> np.ndarray:
    """Triangles for a (rows+1) x (cols+1) vertex grid, wound counter-clockwise from outside."""
    out = []
    for r in range(rows):
        for c in range(cols):
            a = r * (cols + 1) + c
            b = a + cols + 1
            out += [(a, a + 1, b), (a + 1, b + 1, b)]
    return np.array(out, dtype=np.int64)


def ellipsoid(mesh: Mesh, color: str, center, radii, rot=None, seg=(24, 14), lat=(-90.0, 90.0), shade=None):
    cols, rows = seg
    lat0, lat1 = math.radians(lat[0]), math.radians(lat[1])
    rx, ry, rz = radii
    pts, nrms = [], []
    for r in range(rows + 1):
        phi = lat1 + (lat0 - lat1) * r / rows  # top row first
        for c in range(cols + 1):
            th = 2 * math.pi * c / cols
            ux, uy, uz = math.cos(phi) * math.cos(th), math.sin(phi), math.cos(phi) * math.sin(th)
            pts.append((rx * ux, ry * uy, rz * uz))
            nrms.append((ux / rx, uy / ry, uz / rz))
    p, n = np.array(pts), np.array(nrms)
    if rot is not None:
        p, n = p @ rot.T, n @ rot.T
    p = p + np.array(center)
    tris = grid_tris(rows, cols)
    lo, hi = shade if shade else (center[1] - ry, center[1] + ry)
    mesh.add(p, n, color, tris, (lo, hi))


def disc_cylinder(mesh: Mesh, color: str, center, radius: float, height: float, axis: str, seg: int = 24, shade=None):
    """A capped cylinder along the y or z axis."""
    h = height / 2
    ring = [(math.cos(2 * math.pi * i / seg), math.sin(2 * math.pi * i / seg)) for i in range(seg + 1)]

    def place(a, b, along):
        # a, b: circle coordinates; along: position on the axis
        if axis == "y":
            return (a, along, b)
        return (a, b, along)

    pts, nrms, tris = [], [], []
    # side
    for i, (cx, cz) in enumerate(ring):
        pts += [place(radius * cx, radius * cz, h), place(radius * cx, radius * cz, -h)]
        nrms += [place(cx, cz, 0), place(cx, cz, 0)]
    for i in range(seg):
        a, b = 2 * i, 2 * i + 2
        tris += [(a, a + 1, b), (a + 1, b + 1, b)]
    # caps
    for sign in (1, -1):
        base = len(pts)
        pts.append(place(0, 0, sign * h))
        nrms.append(place(0, 0, sign))
        for cx, cz in ring:
            pts.append(place(radius * cx, radius * cz, sign * h))
            nrms.append(place(0, 0, sign))
        for i in range(seg):
            tris.append((base, base + 1 + i, base + 2 + i) if sign < 0 else (base, base + 2 + i, base + 1 + i))
    p = np.array(pts, dtype=np.float64) + np.array(center)
    n = np.array(nrms, dtype=np.float64)
    t = np.array(tris, dtype=np.int64)
    # make sure every face points away from the center (winding depends on the axis mapping)
    v0, v1, v2 = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
    face_n = np.cross(v1 - v0, v2 - v0)
    want = n[t[:, 0]] + n[t[:, 1]] + n[t[:, 2]]
    flip = np.einsum("ij,ij->i", face_n, want) < 0
    t[flip] = t[flip][:, [0, 2, 1]]
    lo, hi = shade if shade else (p[:, 1].min(), p[:, 1].max())
    mesh.add(p, n, color, t, (lo, hi))


def box(mesh: Mesh, color: str, center, size, shade=None):
    sx, sy, sz = (s / 2 for s in size)
    faces = [((1, 0, 0), (0, 1, 0), (0, 0, 1)), ((-1, 0, 0), (0, 1, 0), (0, 0, -1)),
             ((0, 1, 0), (0, 0, 1), (1, 0, 0)), ((0, -1, 0), (0, 0, -1), (1, 0, 0)),
             ((0, 0, 1), (1, 0, 0), (0, 1, 0)), ((0, 0, -1), (-1, 0, 0), (0, 1, 0))]
    half = np.array([sx, sy, sz])
    pts, nrms, tris = [], [], []
    for n, u, v in faces:
        n, u, v = np.array(n), np.array(u), np.array(v)
        base = len(pts)
        for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            pts.append((n + a * u + b * v) * half)
            nrms.append(n)
        tris += [(base, base + 1, base + 2), (base, base + 2, base + 3)]
    p = np.array(pts, dtype=np.float64) + np.array(center)
    t = np.array(tris, dtype=np.int64)
    v0, v1, v2 = p[t[:, 0]], p[t[:, 1]], p[t[:, 2]]
    face_n = np.cross(v1 - v0, v2 - v0)
    nn = np.array(nrms)[t[:, 0]]
    flip = np.einsum("ij,ij->i", face_n, nn) < 0
    t[flip] = t[flip][:, [0, 2, 1]]
    lo, hi = shade if shade else (p[:, 1].min(), p[:, 1].max())
    mesh.add(p, np.array(nrms, dtype=np.float64), color, t, (lo, hi))


# ---------------------------------------------------------------- Moley

def build() -> dict[str, Mesh]:
    body, det, helm, lamp = Mesh(), Mesh(), Mesh(), Mesh()
    whole = (0.0, 4.7)  # shade details against Moley's full height so they match the body

    ellipsoid(body, "fur", (0, 2.1, 0), (1.8, 1.8, 1.8), seg=(36, 22), shade=whole)

    ellipsoid(det, "belly", (0, 1.8, -0.86), (1.22, 1.3, 1.12), seg=(28, 16), shade=whole)
    ellipsoid(det, "belly", (0, 2.32, -1.52), (0.8, 0.55, 0.6), seg=(20, 12), shade=whole)
    ellipsoid(det, "pink", (0, 2.58, -2.08), (0.32, 0.25, 0.24), seg=(14, 8))
    for side in (-1, 1):
        ellipsoid(det, "eye", (side * 0.52, 2.86, -1.52), (0.17, 0.22, 0.1), seg=(12, 8))
        ellipsoid(det, "shine", (side * 0.52 + 0.05, 2.95, -1.61), (0.06, 0.06, 0.03), seg=(8, 5))
        ellipsoid(det, "cheek", (side * 0.98, 2.4, -1.47), (0.21, 0.13, 0.06), seg=(10, 6))
        # huge pink paws, tilted outward, with three cream claws
        rot = rot_z(side * -25)
        paw_c = np.array((side * 1.75, 1.75, -0.95))
        ellipsoid(det, "pink", paw_c, (0.78, 0.6, 0.66), rot=rot, seg=(20, 12), shade=whole)
        for c in (-1, 0, 1):
            off = rot @ np.array((c * 0.42, -0.36, -0.55))
            ellipsoid(det, "claw", paw_c + off, (0.13, 0.13, 0.22), rot=rot, seg=(10, 6), shade=whole)
        ellipsoid(det, "pink", (side * 0.85, 0.3, -0.35), (0.6, 0.3, 0.72), seg=(16, 10), shade=whole)
    ellipsoid(det, "pink", (0, 0.9, 1.8), (0.25, 0.25, 0.36), seg=(12, 8), shade=whole)

    # dented yellow miner helmet: dome, brim, dent, lamp mount
    ellipsoid(helm, "helmet", (0, 3.2, 0.02), (1.52, 1.45, 1.52), seg=(32, 10), lat=(0.0, 90.0), shade=(2.9, 4.7))
    disc_cylinder(helm, "helmet", (0, 3.13, -0.12), 1.72, 0.16, "y", seg=32, shade=(2.6, 4.7))
    d = np.array((0.5, 0.62, -0.6)); d /= np.linalg.norm(d)
    dent_n = d / np.array((1.52, 1.45, 1.52)) ** 2  # ellipsoid normal at that point
    dent_p = np.array((0, 3.2, 0.02)) + d / np.linalg.norm(d / np.array((1.52, 1.45, 1.52)))
    ellipsoid(helm, "dent", dent_p - 0.03 * dent_n / np.linalg.norm(dent_n), (0.34, 0.06, 0.28), rot=align_y(dent_n), seg=(14, 6), shade=(2.9, 4.7))
    box(helm, "metal", (0, 3.75, -1.42), (0.72, 0.62, 0.3))

    disc_cylinder(lamp, "lamp", (0, 3.75, -1.63), 0.31, 0.16, "z", seg=20)

    return {"Body": body, "Details": det, "Helmet": helm, "Headlamp": lamp}


# ---------------------------------------------------------------- GLB writer

def write_glb(meshes: dict[str, Mesh], path: str) -> dict:
    blob = bytearray()
    views, accessors, gl_meshes, nodes = [], [], [], []

    def push(data: bytes, target: int | None) -> int:
        while len(blob) % 4:
            blob.append(0)
        view = {"buffer": 0, "byteOffset": len(blob), "byteLength": len(data)}
        if target:
            view["target"] = target
        blob.extend(data)
        views.append(view)
        return len(views) - 1

    stats = {}
    for name, mesh in meshes.items():
        pos, nrm, uv, idx = mesh.arrays()
        a_pos = len(accessors)
        accessors.append({"bufferView": push(pos.tobytes(), 34962), "componentType": 5126, "count": len(pos),
                          "type": "VEC3", "min": pos.min(0).tolist(), "max": pos.max(0).tolist()})
        accessors.append({"bufferView": push(nrm.tobytes(), 34962), "componentType": 5126, "count": len(nrm), "type": "VEC3"})
        accessors.append({"bufferView": push(uv.tobytes(), 34962), "componentType": 5126, "count": len(uv), "type": "VEC2"})
        accessors.append({"bufferView": push(idx.tobytes(), 34963), "componentType": 5125, "count": idx.size, "type": "SCALAR"})
        gl_meshes.append({"name": name, "primitives": [{
            "attributes": {"POSITION": a_pos, "NORMAL": a_pos + 1, "TEXCOORD_0": a_pos + 2},
            "indices": a_pos + 3, "material": 0}]})
        nodes.append({"name": name, "mesh": len(gl_meshes) - 1})
        stats[name] = {"vertices": int(len(pos)), "triangles": int(idx.size // 3)}

    image_view = push(palette_png(), None)
    nodes.append({"name": "Moley", "children": list(range(len(gl_meshes)))})
    doc = {
        "asset": {"version": "2.0", "generator": "Moley Museum make_moley_glb.py"},
        "scene": 0,
        "scenes": [{"name": "Moley", "nodes": [len(nodes) - 1]}],
        "nodes": nodes,
        "meshes": gl_meshes,
        "materials": [{"name": "MoleyPalette", "pbrMetallicRoughness": {
            "baseColorTexture": {"index": 0}, "metallicFactor": 0.0, "roughnessFactor": 0.85}}],
        "textures": [{"source": 0, "sampler": 0}],
        "samplers": [{"magFilter": 9729, "minFilter": 9729, "wrapS": 33071, "wrapT": 33071}],
        "images": [{"bufferView": image_view, "mimeType": "image/png", "name": "MoleyPalette"}],
        "buffers": [{"byteLength": len(blob)}],
        "bufferViews": views,
        "accessors": accessors,
    }
    js = json.dumps(doc, separators=(",", ":")).encode()
    js += b" " * (-len(js) % 4)
    while len(blob) % 4:
        blob.append(0)
    total = 12 + 8 + len(js) + 8 + len(blob)
    with open(path, "wb") as f:
        f.write(struct.pack("<III", 0x46546C67, 2, total))
        f.write(struct.pack("<II", len(js), 0x4E4F534A) + js)
        f.write(struct.pack("<II", len(blob), 0x004E4942) + bytes(blob))
    return stats


# ---------------------------------------------------------------- preview

def preview(meshes: dict[str, Mesh], path: str) -> None:
    """Software-rasterize front and three-quarter views, to check the model without Studio."""
    from PIL import Image

    tex = np.array(Image.open(__import__("io").BytesIO(palette_png())).convert("RGB"), dtype=np.float64)
    W, H = 420, 480
    views = []
    for yaw in (0.0, 35.0, 180.0):
        zbuf = np.full((H, W), np.inf)
        img = np.full((H, W, 3), (232.0, 222.0, 240.0))
        a = math.radians(yaw)
        # rotate the model, then look along +Z from -Z (the face looks toward -Z)
        R = np.array([[math.cos(a), 0, math.sin(a)], [0, 1, 0], [-math.sin(a), 0, math.cos(a)]])
        light = np.array([-0.4, 0.7, -0.6]); light /= np.linalg.norm(light)
        for mesh in meshes.values():
            pos, nrm, uv, idx = mesh.arrays()
            p = pos.astype(np.float64) @ R.T
            n = nrm.astype(np.float64) @ R.T
            sx = W / 2 - p[:, 0] * 80  # camera looks along +Z: screen right is world -X
            sy = H - 30 - p[:, 1] * 88
            for tri in idx.reshape(-1, 3):
                xs, ys, zs = sx[tri], sy[tri], p[tri, 2]
                area = (xs[1] - xs[0]) * (ys[2] - ys[0]) - (xs[2] - xs[0]) * (ys[1] - ys[0])
                if area >= 0:  # back face (y grows downward on screen)
                    continue
                x0, x1 = int(max(xs.min(), 0)), int(min(xs.max() + 1, W))
                y0, y1 = int(max(ys.min(), 0)), int(min(ys.max() + 1, H))
                if x0 >= x1 or y0 >= y1:
                    continue
                gx, gy = np.meshgrid(np.arange(x0, x1) + 0.5, np.arange(y0, y1) + 0.5)
                w0 = ((xs[1] - gx) * (ys[2] - gy) - (xs[2] - gx) * (ys[1] - gy)) / area
                w1 = ((xs[2] - gx) * (ys[0] - gy) - (xs[0] - gx) * (ys[2] - gy)) / area
                w2 = 1 - w0 - w1
                inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
                if not inside.any():
                    continue
                z = w0 * zs[0] + w1 * zs[1] + w2 * zs[2]
                sub = zbuf[y0:y1, x0:x1]
                hit = inside & (z < sub)
                if not hit.any():
                    continue
                sub[hit] = z[hit]
                uu = w0 * uv[tri[0], 0] + w1 * uv[tri[1], 0] + w2 * uv[tri[2], 0]
                vv = w0 * uv[tri[0], 1] + w1 * uv[tri[1], 1] + w2 * uv[tri[2], 1]
                col = tex[np.clip((vv * TEX_H).astype(int), 0, TEX_H - 1), np.clip((uu * TEX_W).astype(int), 0, TEX_W - 1)]
                nn = w0[..., None] * n[tri[0]] + w1[..., None] * n[tri[1]] + w2[..., None] * n[tri[2]]
                nn /= np.linalg.norm(nn, axis=-1, keepdims=True)
                lit = 0.55 + 0.45 * np.clip(nn @ light, 0, 1)
                img[y0:y1, x0:x1][hit] = (col * lit[..., None])[hit]
        views.append(img)
    Image.fromarray(np.clip(np.concatenate(views, axis=1), 0, 255).astype(np.uint8)).save(path)


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "Moley.glb"
    parts = build()
    stats = write_glb(parts, out)
    total = sum(s["triangles"] for s in stats.values())
    print(json.dumps({"file": out, "meshes": stats, "triangles": total}))
    if "--preview" in sys.argv:
        preview(parts, sys.argv[sys.argv.index("--preview") + 1])
