import random,collections,math
import allsim as A
from stands_all import P as RAW
def expand(w):
    e=dict(w)
    for k,x in w.items():
        if k in A.BRD:
            for r in A.BRD[k]: e[r]=e.get(r,0)+0.5*x
    return e
P={s:(e,expand(w)) for s,(e,w) in RAW.items()}
CAP={k:(4 if k in A.BRD else 5) for k in A.blank()}
def cos(v,w):
    vv={k:v[k]/CAP[k] for k in v if v[k]}
    dot=sum(vv.get(k,0)*x for k,x in w.items())
    return dot/((math.sqrt(sum(x*x for x in vv.values())) or 1)*math.sqrt(sum(x*x for x in w.values())))
def match(v,pool,era,bonus=1.10):
    return max(pool,key=lambda s:cos(v,P[s][1])*(bonus if P[s][0]==era else 1))
def report(bonus=1.10,N=40000,verbose=True):
    out={}
    for name,era in (('P3',3),('P4',4)):
        pool=list(P)
        bad=[(s,match(A.canon(RAW[s][1]),pool,era,bonus)) for s in pool]
        bad=[b for b in bad if b[0]!=b[1]]
        rng=random.Random(1); c=collections.Counter()
        for _ in range(N): c[match(A.legal_random(rng),pool,era,bonus)]+=1
        n=len(pool); cur=[s for s in pool if P[s][0]==era]; x=[s for s in pool if P[s][0]!=era]
        out[name]=dict(bad=bad,zero_cur=[s for s in cur if c[s]==0],low_cur=[(s,round(100*c[s]/N,2)) for s in cur if 0<c[s]/N<0.5/n],
            zero_x=[s for s in x if c[s]==0],high=[(s,round(100*c[s]/N,1)) for s in pool if c[s]/N>min(3/n,.35)],top=[(s,round(100*c[s]/N,1)) for s,_ in c.most_common(6)],c=c)
        if verbose:
            for k,v in out[name].items():
                if k!='c': print(name,k,v)
    return out
if __name__=='__main__': report()
