import random,collections,json
import allsim as A, allsim3 as B
P=B.P; pool=list(P); F=json.load(open('calib.json')); n=len(pool)
BB=json.load(open('best_builds_th2.json'))
def build(s):
    v=A.blank(); v.update(BB[s][1]); return v
def match(v,era,bonus=1.10): return max(pool,key=lambda s:B.cos(v,P[s][1])*F[s]*(bonus if P[s][0]==era else 1))
rng=random.Random(123); res={}
for name,era in (('P3',3),('P4',4)):
    c=collections.Counter(); N=30000
    for _ in range(N): c[match(A.legal_random(rng),era)]+=1
    cur=[s for s in pool if P[s][0]==era]; x=[s for s in pool if P[s][0]!=era]
    bad=[(s,match(build(s),era)) for s in cur]; bad=[b for b in bad if b[0]!=b[1]]
    print(name,'canon misses',bad,'| low cur',[(s,round(100*c[s]/N,2)) for s in cur if c[s]/N<0.5/n],
      '| unreachable cross',[s for s in x if c[s]==0],'| high',[(s,round(100*c[s]/N,1)) for s in pool if c[s]/N>3/n],
      '| cur range %.1f-%.1f%%'%(min(100*c[s]/N for s in cur),max(100*c[s]/N for s in cur)))
    res[name]={s:round(100*c[s]/N,2) for s in pool}
json.dump(res,open('shares.json','w'))
