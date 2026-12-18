"""BVH motion capture files: parse the skeleton and motion, run forward kinematics.

Used by tools/mocap/retarget.py. Pure numpy; works on any BVH whose rotation channels
are Euler angles (CMU, Bandai, Mixamo exports...).
"""
from __future__ import annotations

import numpy as np


class Skeleton:
    """A parsed BVH file.

    names[i], parents[i] (-1 for the root), offsets[i] (rest offset from the parent),
    channels[i] (channel names in file order), motion (frames x channels), frame_time.
    End sites are joints too, named "<parent>_end", with no channels.
    """

    def __init__(self) -> None:
        self.names: list[str] = []
        self.parents: list[int] = []
        self.offsets: list[np.ndarray] = []
        self.channels: list[list[str]] = []
        self.motion = np.zeros((0, 0))
        self.frame_time = 1.0 / 120.0

    @property
    def fps(self) -> float:
        return 1.0 / self.frame_time

    def index(self, name: str) -> int:
        return self.names.index(name)

    def children(self, i: int) -> list[int]:
        return [c for c, p in enumerate(self.parents) if p == i]


def load(path: str) -> Skeleton:
    toks = open(path, encoding="utf-8", errors="replace").read().split()
    sk = Skeleton()
    stack: list[int] = []
    i = 0
    while True:
        t = toks[i]
        i += 1
        if t in ("ROOT", "JOINT"):
            name = toks[i]
            i += 1
            sk.names.append(name)
            sk.parents.append(stack[-1] if stack else -1)
            sk.offsets.append(np.zeros(3))
            sk.channels.append([])
            stack.append(len(sk.names) - 1)
        elif t == "End":
            i += 1  # "Site"
            sk.names.append(sk.names[stack[-1]] + "_end")
            sk.parents.append(stack[-1])
            sk.offsets.append(np.zeros(3))
            sk.channels.append([])
            stack.append(len(sk.names) - 1)
        elif t == "OFFSET":
            sk.offsets[stack[-1]] = np.array([float(toks[i + k]) for k in range(3)])
            i += 3
        elif t == "CHANNELS":
            n = int(toks[i])
            sk.channels[stack[-1]] = toks[i + 1:i + 1 + n]
            i += 1 + n
        elif t == "}":
            stack.pop()
        elif t == "MOTION":
            break
    # "Frames: N" "Frame Time: t"
    nf = int(toks[i + 1])
    sk.frame_time = float(toks[i + 4])
    data = np.array(toks[i + 5:], dtype=float)
    width = sum(len(c) for c in sk.channels)
    sk.motion = data[: nf * width].reshape(nf, width)
    return sk


def axis_rot(axis: str, deg: np.ndarray) -> np.ndarray:
    """Rotation matrices (frames x 3 x 3) about one axis, angles in degrees."""
    a = np.radians(deg)
    c, s = np.cos(a), np.sin(a)
    o, z = np.ones_like(a), np.zeros_like(a)
    if axis == "X":
        m = [[o, z, z], [z, c, -s], [z, s, c]]
    elif axis == "Y":
        m = [[c, z, s], [z, o, z], [-s, z, c]]
    else:
        m = [[c, -s, z], [s, c, z], [z, z, o]]
    return np.moveaxis(np.array(m), [0, 1], [-2, -1])


def fk(sk: Skeleton, frames: np.ndarray | None = None) -> tuple[np.ndarray, np.ndarray]:
    """World positions (F x J x 3) and world rotations (F x J x 3 x 3) of every joint.

    frames: which motion rows (default all). A joint's world rotation turns its rest
    offsets to its children, so world_rot[j] @ offset[child] is that bone now.
    """
    mot = sk.motion if frames is None else sk.motion[frames]
    nf = len(mot)
    nj = len(sk.names)
    pos = np.zeros((nf, nj, 3))
    rot = np.zeros((nf, nj, 3, 3))
    col = 0
    for j in range(nj):
        local = np.broadcast_to(np.eye(3), (nf, 3, 3)).copy()
        p = np.broadcast_to(sk.offsets[j], (nf, 3)).copy()
        for ch in sk.channels[j]:
            v = mot[:, col]
            col += 1
            if ch.endswith("position"):
                p[:, "XYZ".index(ch[0])] = v
            elif ch.endswith("rotation"):
                local = local @ axis_rot(ch[0], v)
        par = sk.parents[j]
        if par < 0:
            pos[:, j] = p
            rot[:, j] = local
        else:
            pos[:, j] = pos[:, par] + np.einsum("fij,j->fi", rot[:, par], sk.offsets[j])
            rot[:, j] = rot[:, par] @ local
    return pos, rot


def rest_positions(sk: Skeleton) -> np.ndarray:
    """Joint positions (J x 3) in the rest pose (all rotations zero, root at origin)."""
    out = np.zeros((len(sk.names), 3))
    for j, par in enumerate(sk.parents):
        out[j] = sk.offsets[j] + (out[par] if par >= 0 else 0.0)
    return out
