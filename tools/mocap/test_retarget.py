#!/usr/bin/env python3
"""Self-test for the retarget maths: python3 tools/mocap/test_retarget.py"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import retarget as r  # noqa: E402

fails = 0


def check(ok: bool, label: str) -> None:
    global fails
    if not ok:
        fails += 1
        print("FAIL:", label)


rng = np.random.default_rng(1)
for _ in range(2000):
    e = rng.uniform([-170, -180, -180], [170, 180, 180])
    m = r.from_euler_yxz(e)
    back = r.euler_yxz(m, e + rng.normal(0, 5, 3))
    if np.abs(r.from_euler_yxz(back) - m).max() > 1e-6:
        check(False, "YXZ Euler round trip %s" % e)
        break
# A thigh raised from hanging to 135 deg stays on one continuous branch with no twist.
mats = np.array([r.from_euler_yxz(np.array([x, 0.0, 0.0])) for x in np.linspace(0, 135, 40)])
path = r.euler_path(mats)
check(abs(path[-1, 0] - 135.0) < 1e-6 and np.abs(path[:, 1:]).max() < 1e-6, "thigh passes horizontal untwisted")
# min_rot turns a onto b.
a, b = r.unit(rng.normal(size=3)), r.unit(rng.normal(size=3))
check(np.allclose(r.min_rot(a, b) @ a, b), "min_rot")
# track_curve hits its keys and never overshoots between monotone keys.
t = np.array([0.0, 1.0, 2.0, 3.0])
v = np.array([[0.0], [10.0], [10.0], [0.0]])
u = np.linspace(0, 3, 61)
c = r.track_curve(t, v, u)
check(np.allclose(r.track_curve(t, v, t), v) and c.max() <= 10.0 + 1e-9, "track_curve")
# Retime: the cut frames land on u = 0, 1, 2, 3.
uu = r.retime_u([10, 20, 25, 40])
check(uu[0] == 0 and uu[10] == 1 and uu[15] == 2 and uu[-1] == 3, "retime_u")
print("mocap self-test:", "ok" if fails == 0 else "%d failed" % fails)
sys.exit(1 if fails else 0)
