import random,collections,math,json
import allsim as A, allsim3 as B
P=B.P; pool=list(P)
F={s:1.0 for s in pool}
def match(v,era,bonus=1.10):
    return max(pool,key=lambda s:B.cos(v,P[s][1])*F[s]*(bonus if P[s][0]==era else 1))
rng=random.Random(7); SAMPLES=[A.legal_random(rng) for _ in range(30000)]
n=len(pool)
for it in range(18):
    share=collections.Counter()
    for era in (3,4):
        for v in SAMPLES: share[match(v,era)]+=1
    tot=2*len(SAMPLES)
    for s in pool:
        p=share[s]/tot; tgt=1/n
        F[s]*= (tgt/max(p,1e-4))**0.04
        F[s]=min(1.20,max(0.80,F[s]))
# evaluate with fresh samples
rng=random.Random(99)
for name,era in (('P3',3),('P4',4)):
    c=collections.Counter(); N=40000
    for _ in range(N): c[match(A.legal_random(rng),era)]+=1
    cur=[s for s in pool if P[s][0]==era]; x=[s for s in pool if P[s][0]!=era]
    bad=[(s,match(A.canon(B.RAW[s][1]),era)) for s in cur]; bad=[b for b in bad if b[0]!=b[1]]
    print(name,'home-era canon misses',bad)
    print('  low current',[(s,round(100*c[s]/N,2)) for s in cur if c[s]/N<0.5/n])
    print('  low cross',[(s,round(100*c[s]/N,3)) for s in x if c[s]/N<0.1/n])
    print('  high',[(s,round(100*c[s]/N,1)) for s in pool if c[s]/N>min(3/n,.35)])
    print('  range current %.2f-%.2f%%'%(min(100*c[s]/N for s in cur),max(100*c[s]/N for s in cur)))
json.dump({s:round(f,3) for s,f in F.items()},open('calib.json','w'),indent=0)
print('factor range',min(F.values()),max(F.values()))
