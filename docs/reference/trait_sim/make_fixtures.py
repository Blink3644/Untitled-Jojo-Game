"""Writes tests/fixtures/trait_sim_reference.json for the GDScript port's parity tests.

Run from this folder: python3 make_fixtures.py
Every float is stored twice: as a number to read, and as the hex of its 64-bit
pattern ("bits") so the GDScript tests can compare bit for bit.
"""
import json, random, collections, struct, math
import allsim as A, allsim3 as B

P = B.P; RAW = B.RAW; pool = list(P)
F_FILE = json.load(open('calib.json'))
BB = json.load(open('best_builds_th2.json'))

def slug(name):
    return name.lower().replace("'", "").replace(' ', '_')

def bits(x):
    return '%016x' % struct.unpack('<Q', struct.pack('<d', float(x)))[0]

def vec(v):
    return {slug(k): x for k, x in v.items() if x}

def match(v, era, F, bonus=1.10):
    return max(pool, key=lambda s: B.cos(v, P[s][1]) * F[s] * (bonus if P[s][0] == era else 1))

def scores(v, era, F, bonus=1.10):
    return [bits(B.cos(v, P[s][1]) * F[s] * (bonus if P[s][0] == era else 1)) for s in pool]

def home_era(s):
    return P[s][0] if P[s][0] in (3, 4) else 4

out = {}

# 1. Expanded profiles (implied root weights), in Python's insertion order.
out['expanded'] = {slug(s): [[slug(k), x] for k, x in P[s][1].items()] for s in pool}

# 2. First legal random builds for seed 1 (checks the RNG port and the generator).
rng = random.Random(1)
out['legal_random_seed1'] = [vec(A.legal_random(rng)) for _ in range(300)]

# 3. Canon-build generator output and full score lists for it.
out['canon'] = {}
for s in pool:
    v = A.canon(RAW[s][1])
    out['canon'][slug(s)] = {'build': vec(v),
                             'match_p3': slug(match(v, 3, F_FILE)), 'match_p4': slug(match(v, 4, F_FILE)),
                             'scores_p3': scores(v, 3, F_FILE)}

# 4. Archetype builds (best_builds_th2.json) land on their Stand in their home era.
out['archetype'] = {}
for s in pool:
    v = A.blank(); v.update(BB[s][1])
    out['archetype'][slug(s)] = {'era': home_era(s), 'winner': slug(match(v, home_era(s), F_FILE)),
                                 'scores': scores(v, home_era(s), F_FILE)}

# 5. evalc.py distribution: seed 123, 30000 builds per era, P3 then P4 from one stream.
def shares(seed, n):
    rng = random.Random(seed); res = {}
    for name, era in (('P3', 3), ('P4', 4)):
        c = collections.Counter()
        for _ in range(n): c[match(A.legal_random(rng), era, F_FILE)] += 1
        res[name] = {slug(s): c[s] for s in pool}
    return res
out['shares_seed123_n30000'] = shares(123, 30000)
out['shares_seed123_n2000'] = shares(123, 2000)

# 6. calib.py with fewer samples and iterations (same algorithm).
def calib(seed, n_samples, iterations):
    F = {s: 1.0 for s in pool}
    def m(v, era): return max(pool, key=lambda s: B.cos(v, P[s][1]) * F[s] * (1.10 if P[s][0] == era else 1))
    rng = random.Random(seed); samples = [A.legal_random(rng) for _ in range(n_samples)]
    n = len(pool)
    for it in range(iterations):
        share = collections.Counter()
        for era in (3, 4):
            for v in samples: share[m(v, era)] += 1
        tot = 2 * len(samples)
        for s in pool:
            p = share[s] / tot; tgt = 1 / n
            F[s] *= (tgt / max(p, 1e-4)) ** 0.04
            F[s] = min(1.20, max(0.80, F[s]))
    return {slug(s): [F[s], bits(F[s])] for s in pool}
out['calib_seed7_n1500_it3'] = calib(7, 1500, 3)

# 7. reach.py search for the first three Stands with fewer steps.
def reach(seed, stands, steps, th=2):
    F = F_FILE; keys = list(A.blank())
    def legal(v):
        if sum(v.values()) != A.BUDGET: return False
        for k, x in v.items():
            if x < 0 or x > (4 if k in A.BRD else 5): return False
            if k in A.BRD and x > 0 and any(v[r] < th for r in A.BRD[k]): return False
        return True
    def sc(v, era): return {s: B.cos(v, P[s][1]) * F[s] * (1.10 if P[s][0] == era else 1) for s in pool}
    def margin(v, s, era):
        d = sc(v, era); own = d[s]; return own - max(x for k, x in d.items() if k != s)
    rng = random.Random(seed); res = {}
    for s in stands:
        era = home_era(s); best = None
        for restart in range(4):
            v = A.blank(); w = B.P[s][1]
            roots = [k for k in sorted(w, key=lambda k: -w[k]) if k in A.roots]
            i = 0
            while sum(v.values()) < A.BUDGET:
                r = roots[i % len(roots)]
                if v[r] < 5: v[r] += 1
                i += 1
                if i > 100: break
            mg = margin(v, s, era)
            for _ in range(steps):
                a, b = rng.choice(keys), rng.choice(keys)
                if v[a] == 0: continue
                u = dict(v); u[a] -= 1; u[b] += 1
                if not legal(u): continue
                mu = margin(u, s, era)
                if mu >= mg: v, mg = u, mu
            if best is None or mg > best[0]: best = (mg, v)
        res[slug(s)] = {'margin': bits(best[0]), 'build': vec(best[1])}
    return res
out['reach_seed3_steps200'] = reach(3, pool[:3], 200)

json.dump(out, open('../../../tests/fixtures/trait_sim_reference.json', 'w'), indent=1)
print('wrote fixtures')
