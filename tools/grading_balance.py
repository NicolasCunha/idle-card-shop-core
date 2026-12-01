"""Grading balance (desktop 3.3.0, docs/sdd/grading.md).

Expected profit per card for each grading service, against the card values of
every collection at the repo root, with the grade odds and multipliers of
desktop/scripts/core/grading.gd (keep both in sync).
Run: python -X utf8 tools/grading_balance.py
"""
import json,random,statistics as st
order=json.load(open('collections.json'))['collections']
vals=[]
for f in order:
    d=json.load(open(f));R=d['rarities'];fac=1
    for c in d['cards']:
        vals.append((d['id'],c['rarity'],c.get('value') or R[c['rarity']]['value']))
by={}
for s,r,v in vals: by.setdefault(r,[]).append(v)
print('cards',len(vals))
for r,l in sorted(by.items(),key=lambda x:st.median(x[1])):
    l=sorted(l);print(f"{r:9} n={len(l):5} min ${l[0]:6.2f} median ${st.median(l):7.2f} max ${l[-1]:7.2f}")
ODDS=[(10,.06),(9,.28),(8,.34),(7,.20),(6,.08),(5,.04)]
MULT={10:6,9:2.5,8:1.4,7:1.0,6:0.8,5:0.6}
ev=sum(p*MULT[g] for g,p in ODDS); print('EV mult',round(ev,3))
TIERS={'Economy':(6,.10,8),'Standard':(15,.20,4),'Express':(40,.35,1)}
fee=lambda t,v:max(TIERS[t][0],TIERS[t][1]*v)
print('\nexpected profit per card (slab sold at market) and chance of a loss')
print('value   '+''.join(f"{t:>22}" for t in TIERS))
for v in [0.15,3,8,12,20,30,40,60,100,200]:
    row=f"${v:<6}"
    for t in TIERS:
        g=v*(ev-1)-fee(t,v)
        lose=sum(p for gr,p in ODDS if v*MULT[gr]-v-fee(t,v)<0)
        row+=f"{g:+11.2f} lose {lose*100:3.0f}%  "
    print(row)
for t in TIERS:
    ok=[v for _,_,v in vals if v*(ev-1)-fee(t,v)>0]
    be=TIERS[t][0]/(ev-1)
    print(f"{t}: break-even raw ${be:.2f}; cards in game worth grading: {len(ok)}/{len(vals)} ({len(ok)/len(vals)*100:.1f}%)")
