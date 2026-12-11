BUDGET=10
import random,collections,json,sys
from stands_all import P
roots=['Resolve','Compassion','Fear','Cunning','Curiosity','Passion','Desire','Ambition','Pride','Composure']
BR=[x[:3] for x in json.load(open('v2.json'))['branches']]
BRD={n:(a,c) for n,a,c in BR}
def blank():
    v={r:0 for r in roots}; v.update({n:0 for n,_,_ in BR}); return v
def legal_random(rng):
    v=blank(); b=BUDGET
    while b:
        o=[r for r in roots if v[r]<5]+[n for n,a,c in BR if v[n]<4 and v[a]>=2 and v[c]>=2]
        v[rng.choice(o)]+=1; b-=1
    return v
def score(v,w): return sum(v[k]*x for k,x in w.items())/sum(w.values())
def match(v,pool,era,bonus=1.25,ret=False):
    sc=sorted(((score(v,P[s][1])*(bonus if P[s][0]==era else 1),s) for s in pool),reverse=True)
    return sc if ret else sc[0][1]
def canon(w):
    v=blank(); b=BUDGET
    for k in w:
        if k in BRD:
            for r in BRD[k]:
                while v[r]<2: v[r]+=1; b-=1
    # greedy by weight minus current fill
    while b>0:
        cands=[(w[k]/(1+v[k]),k) for k in w if v[k]<(4 if k in BRD else 5) and (k not in BRD or all(v[r]>=2 for r in BRD[k]))]
        if not cands: break
        k=max(cands)[1]; v[k]+=1; b-=1
    return v
if __name__=='__main__':
    pools={'P3':( [s for s in P if P[s][0]==3]+[s for s in P if P[s][0]!=3],3),
           'P4':( list(P),4)}
    for name,(pool,era) in pools.items():
        bad=[]
        for s in pool:
            if P[s][0]!=era: continue
            got=match(canon(P[s][1]),pool,era)
            if got!=s: bad.append((s,got))
        print(name,'canon misses',len(bad),bad)
    for name,(pool,era) in pools.items():
        rng=random.Random(1); c=collections.Counter(); N=40000
        for _ in range(N): c[match(legal_random(rng),pool,era)]+=1
        n=len(pool)
        lo_cur=[s for s in pool if P[s][0]==era and c[s]/N<0.5/n]
        lo_x=[s for s in pool if P[s][0]!=era and c[s]/N<0.1/n]
        hi=[s for s in pool if c[s]/N>min(3/n,.35)]
        print(name,'N',n,'low current',[(s,round(100*c[s]/N,2)) for s in lo_cur])
        print('   low cross',[(s,round(100*c[s]/N,2)) for s in lo_x])
        print('   high',[(s,round(100*c[s]/N,2)) for s in hi])
        print('   top5',[(s,round(100*c[s]/N,1)) for s,_ in c.most_common(5)])
