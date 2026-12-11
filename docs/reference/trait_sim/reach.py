import random,json,sys
import allsim as A, allsim3 as B
P=B.P; pool=list(P); F=json.load(open(sys.argv[1] if len(sys.argv)>1 else 'calib.json'))
TH=int(sys.argv[2]) if len(sys.argv)>2 else 2
def legal(v):
    if sum(v.values())!=A.BUDGET: return False
    for k,x in v.items():
        if x<0 or x>(4 if k in A.BRD else 5): return False
        if k in A.BRD and x>0 and any(v[r]<TH for r in A.BRD[k]): return False
    return True
def scores(v,era):
    return {s:B.cos(v,P[s][1])*F[s]*(1.10 if P[s][0]==era else 1) for s in pool}
def margin(v,s,era):
    sc=scores(v,era); own=sc[s]; other=max(x for k,x in sc.items() if k!=s); return own-other
keys=list(A.blank())
def best_build(s,era,rng,steps=1500):
    best=None
    for restart in range(4):
        # seed: allocate to profile roots
        v=A.blank(); w=B.P[s][1]
        roots=[k for k in sorted(w,key=lambda k:-w[k]) if k in A.roots]
        i=0
        while sum(v.values())<A.BUDGET:
            r=roots[i%len(roots)]
            if v[r]<5: v[r]+=1
            i+=1
            if i>100: break
        m=margin(v,s,era)
        for _ in range(steps):
            a,b=rng.choice(keys),rng.choice(keys)
            if v[a]==0: continue
            u=dict(v); u[a]-=1; u[b]+=1
            if not legal(u): continue
            mu=margin(u,s,era)
            if mu>=m: v,m=u,mu
        if best is None or m>best[0]: best=(m,v)
    return best
rng=random.Random(3); fails=[]; res={}
for s in pool:
    era=P[s][0] if P[s][0] in (3,4) else 4
    m,v=best_build(s,era,rng)
    res[s]=(round(m,4),{k:x for k,x in v.items() if x})
    if m<=0: fails.append(s)
print('threshold',TH,'unreachable with clear win:',len(fails),fails)
json.dump(res,open(f'best_builds_th{TH}.json','w'),indent=0)
