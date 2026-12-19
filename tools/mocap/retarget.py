#!/usr/bin/env python3
"""Motion capture (BVH) -> key-pose track for the voxel rig.

    python3 tools/mocap/retarget.py front_kick_135_04            # a clip from library.json
    python3 tools/mocap/retarget.py --all                         # every clip in the library
    python3 tools/mocap/retarget.py my.bvh --frames 750,800,806,875 --side r --name my_kick

Writes data/animation/mocap/<name>.tres (a KeyTrack: the same key format as
front_kick_keys in rig_animation_default.tres, so it can be pasted there or loaded) and
build/mocap/<name>.view.json (the mocap skeleton per frame, for tools/mocap/view.gd).

How it works (README.md in this folder has the long version):
1. Forward kinematics on the BVH gives every joint's world rotation per frame.
2. Rest offset: each rig part takes the rotation of its mocap joint relative to the
   mocap's rest pose (T-pose), times a fixed alignment that turns the rig's rest bone
   (arms hanging, legs straight) onto the mocap's rest bone. So a T-pose arm becomes a
   hanging arm at rest, and every later swing and twist carries over.
3. Facing: the clip is turned so the strike (or the pelvis) faces the rig's forward (-Z).
4. Local rotations (part relative to its parent, VoxelParts.PARENT) become Euler degrees
   in Godot's YXZ order, kept continuous (no 180 flips when a thigh passes horizontal).
5. Retime: four mocap frames (start, contact, end of active, end) map to track time
   u = 0, 1, 2, 3, the same phases RigAnimator._kick_u plays on the move's frame data.
6. Keys: the dense curve is thinned to the fewest keys whose monotone cubic (the curve
   RigAnimator._track_curve draws) stays within --tolerance degrees of the mocap.
"""
from __future__ import annotations

import argparse
import json
import math
import os
import re
import subprocess
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
import bvh  # noqa: E402

LIBRARY = os.path.join(HERE, "library.json")
RIG_REST = os.path.join(HERE, "rig_rest.json")
OUT_TRACKS = os.path.join(ROOT, "data", "animation", "mocap")
OUT_VIEW = os.path.join(ROOT, "build", "mocap")
CACHE = os.environ.get("MOCAP_CACHE", os.path.expanduser("~/.cache/jojo-mocap"))
KEY_TRACK_SCRIPT = "res://scripts/art/key_track.gd"

# Rig part -> (mocap joint whose rotation drives it, mocap joints from that joint to the
# bone's far end, rig pivot the bone starts at, rig pivot it points to). The far end
# chain is summed in the rest pose to get the mocap rest bone. CMU (cgspeed) names.
PARTS: dict[str, tuple[str, list[str], str, str | None]] = {
    "hips": ("Hips", [], "hips", None),
    "torso": ("Spine1", ["Neck", "Neck1", "Head"], "torso", "head"),
    "head": ("Head", ["Head_end"], "head", None),
    "arm_l": ("LeftArm", ["LeftForeArm"], "arm_l", "forearm_l"),
    "forearm_l": ("LeftForeArm", ["LeftHand"], "forearm_l", "hand_l"),
    "hand_l": ("LeftHand", ["LeftFingerBase", "LeftHandIndex1"], "hand_l", None),
    "arm_r": ("RightArm", ["RightForeArm"], "arm_r", "forearm_r"),
    "forearm_r": ("RightForeArm", ["RightHand"], "forearm_r", "hand_r"),
    "hand_r": ("RightHand", ["RightFingerBase", "RightHandIndex1"], "hand_r", None),
    "leg_l": ("LeftUpLeg", ["LeftLeg"], "leg_l", "shin_l"),
    "shin_l": ("LeftLeg", ["LeftFoot"], "shin_l", "foot_l"),
    "foot_l": ("LeftFoot", [], "foot_l", None),
    "leg_r": ("RightUpLeg", ["RightLeg"], "leg_r", "shin_r"),
    "shin_r": ("RightLeg", ["RightFoot"], "shin_r", "foot_r"),
    "foot_r": ("RightFoot", [], "foot_r", None),
}
# VoxelParts.PARENT.
PARENT = {
    "hips": None, "torso": "hips", "head": "torso",
    "arm_l": "torso", "forearm_l": "arm_l", "hand_l": "forearm_l",
    "arm_r": "torso", "forearm_r": "arm_r", "hand_r": "forearm_r",
    "leg_l": "hips", "shin_l": "leg_l", "foot_l": "shin_l",
    "leg_r": "hips", "shin_r": "leg_r", "foot_r": "shin_r",
}
ORDER = list(PARENT)  # parents come first
GROUPS = {
    "all": ORDER,
    "legs": ["hips", "leg_l", "shin_l", "foot_l", "leg_r", "shin_r", "foot_r"],
    "lower": ["hips", "torso", "leg_l", "shin_l", "foot_l", "leg_r", "shin_r", "foot_r"],
    "upper": ["hips", "torso", "head", "arm_l", "forearm_l", "hand_l", "arm_r", "forearm_r", "hand_r"],
    "arms": ["arm_l", "forearm_l", "hand_l", "arm_r", "forearm_r", "hand_r"],
}
# Joints drawn for the side-by-side view (and their end points).
VIEW_BONES = [
    ("Hips", "LowerBack"), ("LowerBack", "Spine1"), ("Spine1", "Neck"), ("Neck", "Head"), ("Head", "Head_end"),
    ("Hips", "LeftUpLeg"), ("LeftUpLeg", "LeftLeg"), ("LeftLeg", "LeftFoot"), ("LeftFoot", "LeftToeBase"),
    ("Hips", "RightUpLeg"), ("RightUpLeg", "RightLeg"), ("RightLeg", "RightFoot"), ("RightFoot", "RightToeBase"),
    ("Neck", "LeftArm"), ("LeftArm", "LeftForeArm"), ("LeftForeArm", "LeftHand"), ("LeftHand", "LeftHandIndex1"),
    ("Neck", "RightArm"), ("RightArm", "RightForeArm"), ("RightForeArm", "RightHand"), ("RightHand", "RightHandIndex1"),
]
# Mocap joint at the far end of each rig part's bone, for the viewer's fit check.
FIT_ENDS = {
    "leg_l": ("LeftUpLeg", "LeftLeg"), "shin_l": ("LeftLeg", "LeftFoot"),
    "leg_r": ("RightUpLeg", "RightLeg"), "shin_r": ("RightLeg", "RightFoot"),
    "arm_l": ("LeftArm", "LeftForeArm"), "forearm_l": ("LeftForeArm", "LeftHand"),
    "arm_r": ("RightArm", "RightForeArm"), "forearm_r": ("RightForeArm", "RightHand"),
    "torso": ("LowerBack", "Neck"),
}
UP = np.array([0.0, 1.0, 0.0])


# --- small rotation helpers ----------------------------------------------------------

def unit(v: np.ndarray) -> np.ndarray:
    n = np.linalg.norm(v, axis=-1, keepdims=True)
    return v / np.maximum(n, 1e-9)


def min_rot(a: np.ndarray, b: np.ndarray) -> np.ndarray:
    """Smallest rotation turning direction a onto direction b."""
    a, b = unit(a), unit(b)
    v = np.cross(a, b)
    c = float(np.dot(a, b))
    if c < -0.999999:
        # Opposite: half a turn about any axis square to a.
        axis = unit(np.cross(a, [1.0, 0, 0]) if abs(a[0]) < 0.9 else np.cross(a, [0, 1.0, 0]))
        return 2.0 * np.outer(axis, axis) - np.eye(3)
    vx = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + vx + vx @ vx / (1.0 + c)


def _axis_angle(axis: np.ndarray, ang: float) -> np.ndarray:
    a = unit(axis)
    k = np.array([[0, -a[2], a[1]], [a[2], 0, -a[0]], [-a[1], a[0], 0]])
    return np.eye(3) + math.sin(ang) * k + (1.0 - math.cos(ang)) * (k @ k)


def mat_quat(m: np.ndarray) -> np.ndarray:
    """Unit quaternion (w, x, y, z) of rotation matrix m (Shepperd: branch on the largest
    diagonal term, so turns near 180 degrees keep the right signs)."""
    tr = m[0, 0] + m[1, 1] + m[2, 2]
    if tr > 0.0:
        s = math.sqrt(tr + 1.0) * 2.0
        q = [0.25 * s, (m[2, 1] - m[1, 2]) / s, (m[0, 2] - m[2, 0]) / s, (m[1, 0] - m[0, 1]) / s]
    elif m[0, 0] > m[1, 1] and m[0, 0] > m[2, 2]:
        s = math.sqrt(1.0 + m[0, 0] - m[1, 1] - m[2, 2]) * 2.0
        q = [(m[2, 1] - m[1, 2]) / s, 0.25 * s, (m[0, 1] + m[1, 0]) / s, (m[0, 2] + m[2, 0]) / s]
    elif m[1, 1] > m[2, 2]:
        s = math.sqrt(1.0 + m[1, 1] - m[0, 0] - m[2, 2]) * 2.0
        q = [(m[0, 2] - m[2, 0]) / s, (m[0, 1] + m[1, 0]) / s, 0.25 * s, (m[1, 2] + m[2, 1]) / s]
    else:
        s = math.sqrt(1.0 + m[2, 2] - m[0, 0] - m[1, 1]) * 2.0
        q = [(m[1, 0] - m[0, 1]) / s, (m[0, 2] + m[2, 0]) / s, (m[1, 2] + m[2, 1]) / s, 0.25 * s]
    q = np.array(q)
    return q / np.linalg.norm(q)


def quat_mat(q: np.ndarray) -> np.ndarray:
    w, x, y, z = q
    return np.array([
        [1 - 2 * (y * y + z * z), 2 * (x * y - w * z), 2 * (x * z + w * y)],
        [2 * (x * y + w * z), 1 - 2 * (x * x + z * z), 2 * (y * z - w * x)],
        [2 * (x * z - w * y), 2 * (y * z + w * x), 1 - 2 * (x * x + y * y)],
    ])


def yaw_rot(deg: float) -> np.ndarray:
    return bvh.axis_rot("Y", np.array([deg]))[0]


def euler_yxz(m: np.ndarray, prev: np.ndarray | None) -> np.ndarray:
    """Godot's rotation_degrees (order YXZ: basis = Ry * Rx * Rz) of rotation m, the
    solution nearest `prev` (degrees), unwrapped so no axis jumps by 360."""
    sx = -m[1, 2]
    x = math.asin(max(-1.0, min(1.0, sx)))
    if abs(math.cos(x)) > 1e-6:
        y = math.atan2(m[0, 2], m[2, 2])
        z = math.atan2(m[1, 0], m[1, 1])
        sols = [np.degrees([x, y, z]), np.degrees([math.pi - x, y + math.pi, z + math.pi])]
    else:
        # Gimbal (X near +-90): only y -+ z is known; keep y where it was.
        y = math.radians(prev[1]) if prev is not None else 0.0
        rest = bvh.axis_rot("Y", np.array([math.degrees(y)]))[0].T @ m  # = Rx * Rz
        x = math.atan2(-rest[1, 2], rest[2, 2])
        z = math.atan2(-rest[0, 1], rest[0, 0])
        sols = [np.degrees([x, y, z])]
    if prev is None:
        prev = np.zeros(3)  # the first frame takes the least twisted of the two
    best, best_d = None, 1e18
    for s in sols:
        s = prev + (s - prev + 180.0) % 360.0 - 180.0
        d = float(np.sum((s - prev) ** 2))
        if d < best_d:
            best, best_d = s, d
    return best


def _euler_pair(m: np.ndarray) -> list[np.ndarray]:
    """Both YXZ Euler solutions (degrees) of rotation m."""
    x = math.asin(max(-1.0, min(1.0, -m[1, 2])))
    if abs(math.cos(x)) < 1e-6:
        return [euler_yxz(m, None)] * 2
    y = math.atan2(m[0, 2], m[2, 2])
    z = math.atan2(m[1, 0], m[1, 1])
    return [np.degrees([x, y, z]), np.degrees([math.pi - x, y + math.pi, z + math.pi])]


def euler_path(mats: np.ndarray, twist_cost: float = 0.2) -> np.ndarray:
    """Euler degrees (F x 3) for a run of rotations: continuous frame to frame, and
    among the paths that are, the least twisted (small Y and Z). Each rotation has two
    Euler solutions; a limb passing through horizontal (X = 90, where the two meet) may
    swap to the other one there. Viterbi over the two choices per frame."""
    n = len(mats)
    if n == 0:
        return np.zeros((0, 3))
    cands = [_euler_pair(m) for m in mats]
    def wrap_to(v: np.ndarray, ref: np.ndarray) -> np.ndarray:
        return ref + (v - ref + 180.0) % 360.0 - 180.0
    def twist(v: np.ndarray) -> float:
        return twist_cost * float(wrap_to(v[1:], np.zeros(2)) @ wrap_to(v[1:], np.zeros(2)))
    val = [[wrap_to(c, np.zeros(3)) for c in cands[0]]]
    cost = [[twist(c) for c in val[0]]]
    back = [[0, 0]]
    for f in range(1, n):
        vrow, crow, brow = [], [], []
        for c in cands[f]:
            best = None
            for k in range(2):
                v = wrap_to(c, val[f - 1][k])
                tot = cost[f - 1][k] + float(np.sum((v - val[f - 1][k]) ** 2)) + twist(v)
                if best is None or tot < best[0]:
                    best = (tot, k, v)
            crow.append(best[0])
            brow.append(best[1])
            vrow.append(best[2])
        val.append(vrow)
        cost.append(crow)
        back.append(brow)
    k = int(np.argmin(cost[-1]))
    out = np.zeros((n, 3))
    for f in range(n - 1, -1, -1):
        out[f] = val[f][k]
        k = back[f][k]
    # The kept values were unwrapped against the best predecessor of each state; walk
    # once more so the chosen path is unwrapped against itself.
    for f in range(1, n):
        out[f] = wrap_to(out[f], out[f - 1])
    return out


def from_euler_yxz(e: np.ndarray) -> np.ndarray:
    ry = bvh.axis_rot("Y", np.array([e[1]]))[0]
    rx = bvh.axis_rot("X", np.array([e[0]]))[0]
    rz = bvh.axis_rot("Z", np.array([e[2]]))[0]
    return ry @ rx @ rz


# --- the track curve RigAnimator draws (port of _track_curve / _track_tangent) --------

def track_curve(times: np.ndarray, vals: np.ndarray, u: np.ndarray) -> np.ndarray:
    """Monotone cubic through vals (K x C) at times (K), sampled at u (N): N x C."""
    n = len(times)
    out = np.empty((len(u), vals.shape[1]))
    tang = np.zeros_like(vals)
    for i in range(1, n - 1):
        a = (vals[i] - vals[i - 1]) / max(times[i] - times[i - 1], 1e-4)
        b = (vals[i + 1] - vals[i]) / max(times[i + 1] - times[i], 1e-4)
        m = (vals[i + 1] - vals[i - 1]) / max(times[i + 1] - times[i - 1], 1e-4)
        cap = 3.0 * np.minimum(np.abs(a), np.abs(b))
        m = np.clip(m, -cap, cap)
        m[a * b <= 0.0] = 0.0
        tang[i] = m
    for k, uu in enumerate(u):
        if uu <= times[0]:
            out[k] = vals[0]
            continue
        if uu >= times[-1]:
            out[k] = vals[-1]
            continue
        i = int(np.searchsorted(times, uu, side="right") - 1)
        i = min(max(i, 0), n - 2)
        dt = max(times[i + 1] - times[i], 1e-4)
        s = (uu - times[i]) / dt
        s2, s3 = s * s, s * s * s
        out[k] = (vals[i] * (2 * s3 - 3 * s2 + 1) + tang[i] * dt * (s3 - 2 * s2 + s)
                  + vals[i + 1] * (-2 * s3 + 3 * s2) + tang[i + 1] * dt * (s3 - s2))
    return out


def euler_mats(e: np.ndarray) -> np.ndarray:
    """Rotation matrices (N x 3 x 3) of YXZ Euler degrees (N x 3)."""
    return bvh.axis_rot("Y", e[:, 1]) @ bvh.axis_rot("X", e[:, 0]) @ bvh.axis_rot("Z", e[:, 2])


def frame_errors(approx: np.ndarray, vals: np.ndarray, n_rot: int, tol: np.ndarray) -> np.ndarray:
    """Per sample, the worst channel error over its tolerance. The first n_rot channel
    triples are Euler rotations, compared as rotations (the angle between the two), since
    near X = 90 very different Euler values are almost the same pose."""
    err = np.abs(approx - vals) / tol
    for k in range(n_rot):
        a = euler_mats(approx[:, 3 * k:3 * k + 3])
        b = euler_mats(vals[:, 3 * k:3 * k + 3])
        tr = np.einsum("nij,nij->n", a, b)
        ang = np.degrees(np.arccos(np.clip((tr - 1.0) * 0.5, -1.0, 1.0)))
        err[:, 3 * k:3 * k + 3] = (ang / tol[3 * k])[:, None]
    return np.max(err, axis=1)


def thin_keys(u: np.ndarray, vals: np.ndarray, fixed: list[int], tol: np.ndarray, max_keys: int,
              n_rot: int = 0) -> list[int]:
    """Fewest sample indices (always including `fixed`) whose track_curve stays within
    tol (per channel) of vals; at most max_keys."""
    keep = sorted(set(fixed))
    while len(keep) < max_keys:
        approx = track_curve(u[keep], vals[keep], u)
        err = frame_errors(approx, vals, n_rot, tol)
        err[keep] = 0.0
        worst = int(np.argmax(err))
        if err[worst] <= 1.0:
            break
        keep = sorted(keep + [worst])
    return keep


# --- clip loading ---------------------------------------------------------------------

def library() -> dict:
    with open(LIBRARY, encoding="utf-8") as f:
        return json.load(f)


def fetch(take: str, lib: dict) -> str:
    """Path of a CMU take's BVH, downloading it into CACHE once (sparse git checkout of
    the GitHub mirror, only that file)."""
    src = lib["sources"]["cmu"]
    subject, _, _ = take.partition("_")
    rel = src["path"].format(dir="%03d" % int(subject), take=take)
    repo = os.path.join(CACHE, "cmu-mocap")
    path = os.path.join(repo, rel)
    if os.path.exists(path):
        return path
    os.makedirs(CACHE, exist_ok=True)
    if not os.path.isdir(os.path.join(repo, ".git")):
        subprocess.run(["git", "clone", "-q", "--depth", "1", "--filter=blob:none", "--no-checkout",
                        src["repo"], repo], check=True)
    subprocess.run(["git", "-C", repo, "checkout", "HEAD", "--", rel], check=True)
    return path


def rig_rest() -> dict[str, np.ndarray]:
    with open(RIG_REST, encoding="utf-8") as f:
        return {k: np.array(v, dtype=float) for k, v in json.load(f)["pivots"].items()}


# --- the retarget ---------------------------------------------------------------------

class Clip:
    def __init__(self, sk: bvh.Skeleton, frames: list[int], side: str, facing: str,
                 mirror: bool, lower: float = 0.0, smooth: int = 0) -> None:
        self.sk = sk
        self.frames = frames
        self.side = side
        self.mirror = mirror
        self.smooth = smooth
        self.idx = np.arange(frames[0], frames[3] + 1)
        self.pos, self.rot = bvh.fk(sk, self.idx)
        self.rest = bvh.rest_positions(sk)
        j = sk.index
        # Mocap rest facing (CMU: +Z forward, +X left), from the hip line.
        lr = self.rest[j("RightUpLeg")] - self.rest[j("LeftUpLeg")]
        self.rest_fwd = unit(np.cross(UP, lr))
        # Facing of the clip: the direction the rig's forward (-Z) is laid along.
        f0 = 0
        if facing.startswith("target:"):
            eff = {"hand_r": "RightHand", "hand_l": "LeftHand", "foot_r": "RightFoot",
                   "foot_l": "LeftFoot"}[facing.split(":", 1)[1]]
            c = frames[1] - frames[0]
            v = self.pos[c, j(eff)] - self.pos[f0, j("Hips")]
        else:
            lr0 = self.pos[f0, j("RightUpLeg")] - self.pos[f0, j("LeftUpLeg")]
            v = np.cross(UP, lr0)
            if facing.startswith("pelvis") and ":" in facing:
                v = yaw_rot(float(facing.split(":", 1)[1])) @ v
        v[1] = 0.0
        self.fwd = unit(v)
        right = np.cross(self.fwd, UP)
        # Mocap world -> rig space (x right, y up, z back).
        self.M = np.array([right, UP, -self.fwd])
        if lower:
            self._lower_leg(lower)
        # Size: rig leg length over mocap leg length.
        rig = rig_rest()
        rig_leg = np.linalg.norm(rig["leg_r"] - rig["shin_r"]) + np.linalg.norm(rig["shin_r"] - rig["foot_r"])
        moc_leg = np.linalg.norm(sk.offsets[j("RightLeg")]) + np.linalg.norm(sk.offsets[j("RightFoot")])
        self.scale = rig_leg / moc_leg
        self.rig = rig

    def _lower_leg(self, deg: float) -> None:
        """Aims the kick lower: swings the striking leg (thigh and everything below it)
        down about the hip by up to `deg`, on the mocap itself, so every later step (hinge
        solve, feet, viewer) sees the lowered leg. The swing scales with how far the thigh
        is raised (none at the stance, all of it from the contact height up), so the stance
        and the set-down are untouched and the chamber drops in proportion."""
        j = self.sk.index
        hip = j("RightUpLeg" if self.side == "r" else "LeftUpLeg")
        knee = j("RightLeg" if self.side == "r" else "LeftLeg")
        below = [hip]
        for k in range(len(self.sk.names)):
            p = self.sk.parents[k]
            while p >= 0 and p != hip:
                p = self.sk.parents[p]
            if p == hip:
                below.append(k)
        thigh = unit(self.pos[:, knee] - self.pos[:, hip])
        raise_deg = np.degrees(np.arccos(np.clip(thigh @ -UP, -1.0, 1.0)))
        c = self.frames[1] - self.frames[0]
        lo, hi = raise_deg[0], raise_deg[c]
        w = np.clip((raise_deg - lo) / max(hi - lo, 1e-3), 0.0, 1.0)
        w = w * w * (3.0 - 2.0 * w)
        right = np.cross(self.fwd, UP)  # turning about it by a positive angle lifts forward
        for f in range(len(self.pos)):
            r = _axis_angle(right, -math.radians(deg * w[f]))
            o = self.pos[f, hip].copy()
            for k in below:
                self.pos[f, k] = o + r @ (self.pos[f, k] - o)
                self.rot[f, k] = r @ self.rot[f, k]

    def _rest_bone(self, part: str) -> np.ndarray | None:
        joint, chain, _, _ = PARTS[part]
        j = self.sk.index
        if not chain:
            return None
        return self.rest[j(chain[-1])] - self.rest[j(joint)]

    def _rig_bone(self, part: str) -> np.ndarray | None:
        _, _, a, b = PARTS[part]
        r = self.rig
        if part.startswith("hand_"):
            side = part[-1]
            return r["hand_" + side] - r["forearm_" + side]
        if part == "head":
            return UP.copy()
        if b is None:
            return None
        return r[b] - r[a]

    def global_rotations(self) -> dict[str, np.ndarray]:
        """Rig-space world rotation (F x 3 x 3) of every part."""
        j = self.sk.index
        M = self.M
        # Q turns the rig's rest facing onto the mocap's rest facing (in rig space).
        q = min_rot(np.array([0, 0, -1.0]), M @ self.rest_fwd)
        out = {}
        for part in ORDER:
            joint = PARTS[part][0]
            moc = self.rest_bone_rig(part, q)
            rigb = self._rig_bone(part)
            s = min_rot(rigb, moc) if (moc is not None and rigb is not None) else np.eye(3)
            c = q @ s
            d = np.einsum("ij,fjk,lk->fil", M, self.rot[:, j(joint)], M)  # M R M^T
            out[part] = d @ c
        # The chest is one rigid part on the rig but a bending chain (LowerBack, Spine,
        # Spine1) in the mocap, so Spine1 alone tips it too far in a hunch. Aim it along
        # the whole back instead (lower back to neck), turned with the shoulder line.
        out["torso"] = self._torso_frames()
        # Knees and elbows are hinges on the rig (the shin and forearm turn about their
        # own X only). Mocap joints have three free axes, so the plain carry-over above
        # spreads one bend over X, Y and Z, and blending that against the stance's clean
        # X bends swings the limb through odd shapes. So each limb is solved like
        # two-bone IK: the upper bone points where the mocap's does, turned about itself
        # so the hinge axis lies across the mocap's bend; the lower bone is one X turn.
        for upper, lower, sign in (("arm_l", "forearm_l", 1.0), ("arm_r", "forearm_r", 1.0),
                                   ("leg_l", "shin_l", -1.0), ("leg_r", "shin_r", -1.0)):
            out[upper], out[lower] = self._solve_hinge(upper, lower, sign, out[upper], out[lower])
            if self.smooth > 0:
                out[upper], out[lower] = self._smooth_limb(out[upper], out[lower])
        return out

    def _smooth_limb(self, g_up: np.ndarray, g_lo: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        """Averages an upper limb's rotation (quaternions) and its hinge angle over
        self.smooth mocap frames each side, keeping the lower part a pure X turn. For a take
        with noisy markers, where the hinge solve on a near-straight limb (whose bend
        direction the markers barely define) jumps about from frame to frame."""
        n = len(g_up)
        loc = np.einsum("fji,fjk->fik", g_up, g_lo)  # lower part relative to upper: X turn
        hinge = np.arctan2(loc[:, 2, 1], loc[:, 1, 1])
        q = np.array([mat_quat(m) for m in g_up])
        for f in range(1, n):
            if float(np.dot(q[f], q[f - 1])) < 0.0:
                q[f] = -q[f]
        k = self.smooth
        up = np.empty_like(g_up)
        lo = np.empty_like(g_lo)
        for f in range(n):
            a, b = max(0, f - k), min(n, f + k + 1)
            qm = q[a:b].sum(axis=0)
            up[f] = quat_mat(qm / np.linalg.norm(qm))
            hm = float(np.unwrap(hinge[a:b]).mean())
            lo[f] = up[f] @ bvh.axis_rot("X", np.array([math.degrees(hm)]))[0]
        return up, lo

    def _torso_frames(self) -> np.ndarray:
        j = self.sk.index
        def frame(up: np.ndarray, right: np.ndarray) -> np.ndarray:
            y = unit(up)
            x = unit(right - y * (right @ y))
            return np.stack([x, y, np.cross(x, y)], axis=-1)
        rb = unit(self._rig_bone("torso"))
        rig_rest = frame(rb, np.array([1.0, 0, 0]))
        back = (self.pos[:, j("Neck")] - self.pos[:, j("LowerBack")]) @ self.M.T
        sh = (self.pos[:, j("RightArm")] - self.pos[:, j("LeftArm")]) @ self.M.T
        out = np.empty((len(back), 3, 3))
        for f in range(len(back)):
            out[f] = frame(back[f], sh[f]) @ rig_rest.T
        return out

    def _solve_hinge(self, upper: str, lower: str, sign: float, g_up: np.ndarray,
                     g_lo: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
        b0 = unit(self._rig_bone(upper))
        l0 = unit(self._rig_bone(lower))
        x0 = unit(np.array([1.0, 0, 0]) - b0 * b0[0])
        y0 = np.cross(b0, x0)
        rest = np.stack([x0, y0, b0], axis=1)  # columns: hinge, side, bone
        n = len(g_up)
        new_up = np.empty_like(g_up)
        new_lo = np.empty_like(g_lo)
        for f in range(n):
            b = unit(g_up[f] @ b0)
            t = unit(g_lo[f] @ l0)
            h = np.cross(b, t)
            bend = math.degrees(math.asin(min(1.0, float(np.linalg.norm(h)))))
            if float(np.dot(b, t)) < 0.0:
                bend = 180.0 - bend
            # The carried-over hinge axis, for a limb near straight (bend direction unknown).
            xm = g_up[f] @ x0
            xm = unit(xm - b * float(np.dot(xm, b)))
            h = unit(h) * sign if bend > 1e-3 else xm
            if float(np.dot(h, xm)) < 0.0 and bend < 30.0:
                h = -h  # a slight over-straightening, not a flip of the whole limb
            w = min(max((bend - 5.0) / 20.0, 0.0), 1.0)
            w = w * w * (3.0 - 2.0 * w)
            h = unit(w * h + (1.0 - w) * xm)
            h = unit(h - b * float(np.dot(h, b)))
            cur = np.stack([h, np.cross(b, h), b], axis=1)
            r_up = cur @ rest.T
            # The part's X (the hinge the lower bone turns about) is not quite square to
            # the bone on the rig, so turn the upper bone about itself until the lower
            # bone's target lies on the cone the hinge can reach (else it misses by the
            # rest pose's elbow carry angle).
            side = np.cross(b, h)
            den = abs(float(np.dot(x0, np.array([1.0, 0, 0])))) * float(np.dot(side, t))
            if abs(den) > 0.05:
                s = (float(l0[0]) - float(b0[0]) * float(np.dot(b, t))) / den
                phi = math.asin(min(1.0, max(-1.0, s)))
                r_up = _axis_angle(b, phi) @ r_up
            new_up[f] = r_up
            # Lower bone: one turn about the upper part's X onto the mocap's direction.
            tl = new_up[f].T @ t
            ang = math.atan2(tl[2], tl[1]) - math.atan2(l0[2], l0[1])
            ang = (ang + math.pi) % (2.0 * math.pi) - math.pi
            new_lo[f] = new_up[f] @ bvh.axis_rot("X", np.array([math.degrees(ang)]))[0]
        return new_up, new_lo

    def rest_bone_rig(self, part: str, q: np.ndarray) -> np.ndarray | None:
        b = self._rest_bone(part)
        return None if b is None else q.T @ (self.M @ b)

    def local_eulers(self) -> dict[str, np.ndarray]:
        g = self.global_rotations()
        out = {}
        for part in ORDER:
            par = PARENT[part]
            loc = g[part] if par is None else np.transpose(g[par], (0, 2, 1)) @ g[part]
            out[part] = euler_path(loc)
        if self.mirror:
            out = mirror_pose(out)
        return out

    def hips_offset(self) -> np.ndarray:
        j = self.sk.index
        d = (self.pos[:, j("Hips")] - self.pos[0, j("Hips")]) @ self.M.T * self.scale
        if self.mirror:
            d[:, 0] *= -1.0
        return d

    def support_foot(self, side: str) -> tuple[np.ndarray, np.ndarray]:
        """Support foot's heel rise (metres, rig scale) and yaw turn (degrees, + = toes
        turn left) from the first frame."""
        j = self.sk.index
        name = "LeftFoot" if side == "l" else "RightFoot"
        toe = "LeftToeBase" if side == "l" else "RightToeBase"
        if self.mirror:
            name, toe = (name.replace("Left", "R_").replace("Right", "Left").replace("R_", "Right"),
                         toe.replace("Left", "R_").replace("Right", "Left").replace("R_", "Right"))
        rise = (self.pos[:, j(name), 1] - self.pos[0, j(name), 1]) * self.scale
        fv = (self.pos[:, j(toe)] - self.pos[:, j(name)]) @ self.M.T
        yaw = np.degrees(np.unwrap(np.arctan2(-fv[:, 0], -fv[:, 2])))
        yaw -= yaw[0]
        if self.mirror:
            yaw = -yaw
        return rise, yaw

    def view_points(self) -> dict[str, np.ndarray]:
        """Mocap joint positions in rig space and size, hips over the origin at frame 0."""
        j = self.sk.index
        names = sorted({n for b in VIEW_BONES for n in b})
        base = self.pos[0, j("Hips")].copy()
        base[1] = 0.0
        floor = min(self.pos[0, j("LeftToeBase"), 1], self.pos[0, j("RightToeBase"), 1])
        out = {}
        for n in names:
            p = (self.pos[:, j(n)] - base) @ self.M.T * self.scale
            p[:, 1] -= floor * self.scale
            if self.mirror:
                p[:, 0] *= -1.0
            out[n] = p
        if self.mirror:
            out = {swap_side_joint(k): v for k, v in out.items()}
        return out


def swap_side(part: str) -> str:
    if part.endswith("_l"):
        return part[:-2] + "_r"
    if part.endswith("_r"):
        return part[:-2] + "_l"
    return part


def swap_side_joint(name: str) -> str:
    if name.startswith("Left"):
        return "Right" + name[4:]
    if name.startswith("Right"):
        return "Left" + name[5:]
    return name


def mirror_pose(p: dict[str, np.ndarray]) -> dict[str, np.ndarray]:
    """Left-right mirror, as RigAnimator._side does: swap sides, negate yaw and roll."""
    out = {}
    for k, v in p.items():
        w = v.copy()
        w[:, 1] *= -1.0
        w[:, 2] *= -1.0
        out[swap_side(k)] = w
    return out


def stance_pose() -> dict[str, np.ndarray]:
    """The game's stance (stance_pose in rig_animation_default.tres), degrees per part."""
    path = os.path.join(ROOT, "data", "animation", "rig_animation_default.tres")
    txt = open(path, encoding="utf-8").read()
    block = txt[txt.index("stance_pose = {"):]
    block = block[: block.index("}") + 1]
    out = {}
    for name, vec in re.findall(r'"(\w+)": Vector3\(([^)]*)\)', block):
        out[name] = np.array([float(x) for x in vec.split(",")])
    return out


def retime_u(frames: list[int], settle: float = 0.0, lead: float = 0.0) -> np.ndarray:
    """Track time u of every mocap frame from frames[0] to frames[3]. With settle > 0 the
    recovery frames end at u 3 - settle, leaving the rest of the recovery to ease back
    into the stance (a clip cut mid-motion would otherwise pop to the stance at the end).
    lead does the same at the start: the startup frames begin at u lead."""
    a, b, c, d = frames
    out = []
    for f in range(a, d + 1):
        if f <= b:
            out.append(lead + (f - a) / max(b - a, 1) * (1.0 - lead))
        elif f <= c:
            out.append(1.0 + (f - b) / max(c - b, 1))
        else:
            out.append(2.0 + (f - c) / max(d - c, 1) * (1.0 - settle))
    return np.array(out)


def window_w(uu: np.ndarray, fx: dict) -> np.ndarray:
    """0..1 weight over track time: eases in over fx["in"] = [u0, u1], holds, and eases
    out over fx["out"] = [u2, u3] (smoothstep both ways)."""
    a0, a1 = fx["in"]
    b0, b1 = fx["out"]
    w_in = np.clip((uu - a0) / max(a1 - a0, 1e-6), 0.0, 1.0)
    w_out = np.clip((uu - b0) / max(b1 - b0, 1e-6), 0.0, 1.0)
    return (w_in * w_in * (3 - 2 * w_in)) * (1.0 - w_out * w_out * (3 - 2 * w_out))


def build(spec: dict, bvh_path: str, args: argparse.Namespace) -> dict:
    sk = bvh.load(bvh_path)
    frames = [int(x) for x in spec["frames"]]
    if not (0 <= frames[0] < frames[1] <= frames[2] < frames[3] < len(sk.motion)):
        raise SystemExit(f"{spec['name']}: frames {frames} must rise and fit in {len(sk.motion)} frames")
    side = spec.get("side", "r")
    clip = Clip(sk, frames, side, spec.get("facing", "pelvis"), mirror=(side == "l"),
                lower=float(spec.get("lower", 0.0)), smooth=int(spec.get("smooth", 0)))
    parts = []
    for p in spec.get("parts", "all").split("+"):
        parts += GROUPS.get(p, [p])
    parts = [p for p in ORDER if p in parts]
    eul = clip.local_eulers()
    # fixed: parts posed by hand instead, for a joint the take tracks badly (141_14's foot
    # markers fold the foot onto the shin and spin it). {"pose": degrees, "in": [u0, u1],
    # "out": [u2, u3]}: the stance pose until u0, easing to "pose" by u1, held, and back to
    # the stance from u2 to u3 (track time u, see retime_u).
    fixed = spec.get("fixed", {})
    if fixed:
        stance = stance_pose()
        uu = retime_u(frames, float(spec.get("settle", 0.0)), float(spec.get("lead", 0.0)))
        for p_, fx in fixed.items():
            w = window_w(uu, fx)
            base = stance.get(p_, np.zeros(3))
            eul[p_] = base[None, :] + (np.asarray(fx["pose"], dtype=float) - base)[None, :] * w[:, None]
    # offset: degrees added to a part over a window (same "in"/"out" easing as fixed), for a
    # take that starts from another stance: 141_14's kicker starts turned ~55 deg from ours,
    # so its foot skims the floor as it swings through; more knee early lifts it clear.
    # A part may list several windows (lift on the way out and on the way back).
    uu = retime_u(frames, float(spec.get("settle", 0.0)), float(spec.get("lead", 0.0)))
    for p_, fxs in spec.get("offset", {}).items():
        for fx in (fxs if isinstance(fxs, list) else [fxs]):
            eul[p_] = eul[p_] + np.asarray(fx["pose"], dtype=float)[None, :] * window_w(uu, fx)[:, None]
    # knee_lock: the most a knee may open (shin X, degrees, <= 0), for a take whose knee
    # snaps past straight at full extension (the rig's knee would bend backwards).
    if "knee_lock" in spec:
        for p_ in ("shin_l", "shin_r"):
            eul[p_][:, 0] = np.minimum(eul[p_][:, 0], float(spec["knee_lock"]))
    hips = clip.hips_offset()
    travel = float(spec.get("travel", args.travel))
    hips[:, 0] *= travel
    hips[:, 2] *= travel
    settle = float(spec.get("settle", 0.0))
    lead = float(spec.get("lead", 0.0))
    u = retime_u(frames, settle, lead)

    # Channels to thin together: every part's Euler degrees, hips (cm), heel, turn.
    chans = [eul[p] for p in parts]
    tol = [np.full(3, args.tolerance)] * len(parts)
    chans.append(hips * 100.0)
    tol.append(np.full(3, args.tolerance * 0.5))
    support = spec.get("support", "")
    heel = turn = None
    if support:
        rise, yaw = clip.support_foot(support)
        heel = np.clip(rise / args.heel_lift, 0.0, 1.0)
        turn = yaw
        # pivot: {"turn": degrees, "heel": 0..1, "in", "out"} added to the support foot,
        # for a take whose kicker doesn't turn on the standing foot (141_14).
        pv = spec.get("pivot")
        if pv:
            w = window_w(u, pv)
            turn = turn + float(pv.get("turn", 0.0)) * w
            heel = np.clip(heel + float(pv.get("heel", 0.0)) * w, 0.0, 1.0)
        chans.append(np.stack([heel * 20.0, turn, np.zeros_like(turn)], axis=1))
        tol.append(np.array([1.0, args.tolerance, 1.0]))
    vals = np.concatenate(chans, axis=1)
    tolv = np.concatenate(tol)
    # Phase boundaries are always keys, so contact lands on the move's first active frame.
    fixed = [0, frames[1] - frames[0], frames[2] - frames[0], len(u) - 1]
    keep = thin_keys(u, vals, fixed, tolv, int(spec.get("max_keys", args.max_keys)), n_rot=len(parts))
    approx = track_curve(u[keep], vals[keep], u)
    err = frame_errors(approx[:, : 3 * len(parts)], vals[:, : 3 * len(parts)], len(parts),
                       np.ones(3 * len(parts)))
    ends = spec.get("ends", args.ends)

    keys = []
    for n, i in enumerate(keep):
        pose = {p: eul[p][i] for p in parts}
        key = {"u": round(float(u[i]), 4), "pose": pose, "hips": hips[i]}
        if support:
            key["heel"] = round(float(heel[i]), 3)
            key["turn"] = round(float(turn[i]), 1)
        first, last = n == 0 and not lead, n == len(keep) - 1 and not settle
        if (first and ends in ("stance", "start")) or (last and ends in ("stance", "end")):
            key = {"u": key["u"], "pose": {}, "hips": np.zeros(3)}
            if support:
                key["heel"] = 0.0
                key["turn"] = 0.0
        keys.append(key)
    if lead:
        # The clip's first frame is a real key; the stance leads into it from u 0.
        start = {"u": 0.0, "pose": {}, "hips": np.zeros(3)}
        if support:
            start["heel"] = 0.0
            start["turn"] = 0.0
        keys.insert(0, start)
    if settle:
        # The clip's last frame is a real key; the stance follows at the end of the recovery.
        # settle_keys shape the way there (a clip cut mid-motion, e.g. a kick that steps
        # through, needs the leg pulled back in the air): each gives "u" and any of "pose"
        # (parts, degrees), "heel", "turn"; everything it leaves out runs in a straight
        # line from the last mocap key to the stance (stance_pose in the rig tuning).
        stance = stance_pose()
        last = keys[-1]
        u_last = float(last["u"])
        for sk_ in spec.get("settle_keys", []):
            uk = float(sk_["u"])
            w = (uk - u_last) / max(3.0 - u_last, 1e-6)
            pose = {}
            for p_ in parts:
                a_ = np.asarray(last["pose"].get(p_, stance.get(p_, np.zeros(3))), dtype=float)
                b_ = stance.get(p_, np.zeros(3))
                pose[p_] = np.asarray(sk_.get("pose", {}).get(p_, a_ + (b_ - a_) * w), dtype=float)
            key = {"u": uk, "pose": pose, "hips": np.asarray(last["hips"]) * (1.0 - w)}
            if support:
                key["heel"] = float(sk_.get("heel", last["heel"] * (1.0 - w)))
                key["turn"] = float(sk_.get("turn", last["turn"] * (1.0 - w)))
            keys.append(key)
        end = {"u": 3.0, "pose": {} if ends in ("stance", "end") else dict(keys[-1]["pose"]),
               "hips": np.zeros(3) if ends in ("stance", "end") else keys[-1]["hips"]}
        if support:
            end["heel"] = 0.0 if ends in ("stance", "end") else keys[-1]["heel"]
            end["turn"] = 0.0 if ends in ("stance", "end") else keys[-1]["turn"]
        keys.append(end)

    fps = sk.fps
    native = [round((frames[1] - frames[0]) * 60.0 / fps), round((frames[2] - frames[1]) * 60.0 / fps),
              round((frames[3] - frames[2]) * 60.0 / fps)]
    info = {
        "name": spec["name"], "keys": keys, "parts": parts, "native": native,
        "frames": frames, "fps": fps, "max_err": float(err.max()) if err.size else 0.0,
        "mean_err": float(err.mean()) if err.size else 0.0,
    }
    # Viewer data: mocap skeleton per mocap frame, with its track time.
    pts = clip.view_points()
    info["view"] = {
        "name": spec["name"], "u": u.tolist(), "native": native,
        "bones": [[swap_side_joint(a), swap_side_joint(b)] if clip.mirror else [a, b] for a, b in VIEW_BONES],
        "fit": {(swap_side(k) if clip.mirror else k): ([swap_side_joint(x) for x in v] if clip.mirror else list(v))
                for k, v in FIT_ENDS.items()},
        "points": {k: np.round(v, 4).tolist() for k, v in pts.items()},
        "dense": {p: np.round(eul[p], 2).tolist() for p in ORDER},
        "dense_hips": np.round(clip.hips_offset() * [travel, 1.0, travel], 4).tolist(),
        "parts": parts,
    }
    return info


# --- output ---------------------------------------------------------------------------

def gd_num(x: float, digits: int = 2) -> str:
    x = round(float(x), digits)
    if x == 0:
        x = 0.0
    return ("%d" % x) if x == int(x) else ("%g" % x)


def gd_vec(v: np.ndarray, digits: int = 1) -> str:
    return "Vector3(%s)" % ", ".join(gd_num(c, digits) for c in v)


def gd_keys(keys: list[dict]) -> str:
    out = []
    for k in keys:
        pose = ", ".join('"%s": %s' % (p, gd_vec(v)) for p, v in k["pose"].items())
        s = '{"u": %s, "pose": {%s}, "hips": %s' % (gd_num(k["u"], 4), pose, gd_vec(k["hips"], 3))
        if "heel" in k:
            s += ', "heel": %s, "turn": %s' % (gd_num(k["heel"]), gd_num(k["turn"]))
        out.append(s + "}")
    return "[" + ", ".join(out) + "]"


def gd_str(s: str) -> str:
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'


def write_track(spec: dict, info: dict, lib: dict) -> str:
    lic = lib["licenses"][spec.get("license", "cmu")]
    os.makedirs(OUT_TRACKS, exist_ok=True)
    path = os.path.join(OUT_TRACKS, spec["name"] + ".tres")
    src = spec.get("take", spec.get("bvh", ""))
    text = (
        '[gd_resource type="Resource" script_class="KeyTrack" load_steps=2 format=3]\n\n'
        f'[ext_resource type="Script" path="{KEY_TRACK_SCRIPT}" id="1"]\n\n'
        "[resource]\n"
        'script = ExtResource("1")\n'
        f"keys = {gd_keys(info['keys'])}\n"
        f"category = {gd_str(spec.get('category', ''))}\n"
        f"description = {gd_str(spec.get('description', ''))}\n"
        f"source = {gd_str(src)}\n"
        f"license = {gd_str(lic['name'])}\n"
        f"credit = {gd_str(lic['credit'])}\n"
        f"mocap_frames = PackedInt32Array({', '.join(str(f) for f in info['frames'])})\n"
        f"native_frames = Vector3i({', '.join(str(n) for n in info['native'])})\n"
        f"parts = PackedStringArray({', '.join(gd_str(p) for p in info['parts'])})\n"
    )
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)
    os.makedirs(OUT_VIEW, exist_ok=True)
    with open(os.path.join(OUT_VIEW, spec["name"] + ".view.json"), "w", encoding="utf-8") as f:
        json.dump(info["view"], f)
    return path


def report(spec: dict, info: dict, path: str) -> None:
    st, ac, rc = info["native"]
    line = (f"{spec['name']}: {len(info['keys'])} keys, mocap {st}/{ac}/{rc} game frames "
            f"(startup/active/recovery at 60 fps), fit max {info['max_err']:.1f} deg "
            f"mean {info['mean_err']:.2f} -> {os.path.relpath(path, ROOT)}")
    move = spec.get("move")
    if move:
        mp = os.path.join(ROOT, "data", "combat", move + ".tres")
        if os.path.exists(mp):
            txt = open(mp, encoding="utf-8").read()
            fd = {}
            for k in ("startup", "active", "recovery"):
                for ln in txt.splitlines():
                    if ln.startswith(k + " = "):
                        fd[k] = int(ln.split("=")[1])
            if len(fd) == 3:
                line += (f"\n    {move} plays it at {fd['startup']}/{fd['active']}/{fd['recovery']}: startup x"
                         f"{fd['startup'] / max(st, 1):.2f}, recovery x{fd['recovery'] / max(rc, 1):.2f}")
    print(line)


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("clip", nargs="?", help="library clip name, or a .bvh path")
    ap.add_argument("--all", action="store_true", help="every clip in library.json")
    ap.add_argument("--frames", help="start,contact,active_end,end mocap frames (for a .bvh path)")
    ap.add_argument("--side", default="r", help="striking side in the mocap: r, or l (mirrored to r)")
    ap.add_argument("--support", default="", help="support foot (l/r, after mirroring) for heel and turn")
    ap.add_argument("--facing", default="pelvis", help="pelvis, pelvis:<deg>, or target:hand_r|foot_r|...")
    ap.add_argument("--parts", default="all", help="all, legs, lower, upper, arms, or parts joined by +")
    ap.add_argument("--name", help="output name (default from the clip)")
    ap.add_argument("--travel", type=float, default=0.35,
                    help="share of the mocap's forward/side hip travel kept (the fighter's capsule does not move)")
    ap.add_argument("--ends", default="stance", help="stance: first and last keys are the game stance; mocap: keep both; start or end: stance at that end only")
    ap.add_argument("--tolerance", type=float, default=4.0, help="max degrees a thinned key curve may stray")
    ap.add_argument("--max-keys", type=int, default=24)
    ap.add_argument("--heel-lift", type=float, default=0.06, help="tuning.kick_heel_lift (heel 1.0 = this many metres)")
    args = ap.parse_args()
    lib = library()
    specs = []
    if args.all:
        specs = lib["clips"]
    elif args.clip and args.clip.endswith(".bvh"):
        if not args.frames:
            ap.error("a .bvh path needs --frames start,contact,active_end,end")
        specs = [{"name": args.name or os.path.splitext(os.path.basename(args.clip))[0], "bvh": args.clip,
                  "frames": [int(x) for x in args.frames.split(",")], "side": args.side,
                  "support": args.support, "facing": args.facing, "parts": args.parts,
                  "license": "cmu"}]
    elif args.clip:
        found = [c for c in lib["clips"] if c["name"] == args.clip]
        if not found:
            ap.error(f"no clip '{args.clip}' in library.json")
        specs = found
    else:
        ap.error("name a clip, a .bvh path, or --all")
    for spec in specs:
        path = spec.get("bvh") or fetch(spec["take"], lib)
        info = build(spec, path, args)
        out = write_track(spec, info, lib)
        report(spec, info, out)


if __name__ == "__main__":
    main()
