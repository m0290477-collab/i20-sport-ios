# Build 19 (owner): Legends cut to the top 3 per sport. Soccer: Ronaldo #1, Messi #2 (pinned rivalry), #3 by real titles.
# Sports whose categories share one honours basis: lexicographic on that basis (the existing ranking).
# Mixed-basis sports: category #1s first (by total titles), then #2s ... Unique ranks 1..3.
import json,collections,sys
p='/workspace/projects-src/i20-sport-ios/App/Resources/legends.json'
j=json.load(open(p));L=j['legends']
by=collections.defaultdict(list)
for l in L: by[l['sport']].append(l)
def tcount(l): return sum(i.get('count',0) or 0 for g in l.get('titles',[]) for i in g.get('items',[]))
keep=[]
for s,ls in by.items():
    same=len({tuple(b['key'] for b in (l.get('rankBasis') or [])) for l in ls})==1
    if same: key=lambda l: tuple(-(b.get('value') or 0) for b in l['rankBasis'])+(l.get('rank') or 99,-tcount(l))
    else: key=lambda l: (l.get('rank') or 99, -tcount(l))
    srt=sorted(ls,key=key)
    if s=='soccer':
        ids={x['id']:x for x in ls}
        srt=[ids['ronaldo'],ids['messi']]+[x for x in srt if x['id'] not in('ronaldo','messi')]
    top=srt[:3]
    for i,l in enumerate(top): l['rank']=i+1
    keep+=top
    print(s,[l['id'] for l in top])
ids={l['id'] for l in keep}
j['legends']=[l for l in L if l['id'] in ids]
j['matchups']=[m for m in j['matchups'] if m['a'] in ids and m['b'] in ids]
print(len(j['legends']),'legends',len(j['matchups']),'matchups',[ (m['a'],m['b']) for m in j['matchups']])
if '-w' in sys.argv: json.dump(j,open(p,'w'),ensure_ascii=False,separators=(',',':'))
