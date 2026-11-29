import re,sys,json,urllib.request,urllib.parse,html
def get(u,b=False):
    r=urllib.request.urlopen(urllib.request.Request(u,headers={"User-Agent":"Mozilla/5.0"}),timeout=40).read()
    return r if b else r.decode('utf8','replace')
items=[l.split() for l in """SpliceSound 218318
Rosa-Orenes256 538422
LudwigMueller 548549
tommorawe 19825
connersaw8 161662
Luisa_Sanchez 813410
Luisa_Sanchez 816988
qubodup 182571
Sandermotions 494361
huubjeroen 113698
bigmac4029 120508
Hann90 518048
vhschool2019 716930
Na%C3%AFma 510026
rabeladdie 828060
musita182 261267
bittermelonheart 555042
PerMagnusLindborg 324246
rvdw2004 709669
apovedq 585747
1UpArcade 316977
hashtagsmcgee 851452
bowlingballout 860786
martinimeniscus 162886
kletton97 710041
gprosser 412863
jamesdrake89 662265
Mr_KeybOred 377148
PhilllChabbb 268865
Breviceps 462862
friendlyjoe 871008
ticr2 560021
craigsmith 486210""".splitlines()]
meta={}
for user,sid in items:
    try:
        h=get(f"https://freesound.org/people/{user}/sounds/{sid}/")
    except Exception as e:
        print("ERR",sid,e); continue
    lic = "CC0" if re.search(r'creativecommons\.org/publicdomain/zero',h) else ("OTHER:"+",".join(set(re.findall(r'creativecommons\.org/licenses/[a-z\-]+/[0-9.]+',h))))
    t=re.search(r'<meta property="og:title" content="([^"]*)"',h); title=html.unescape(t.group(1)) if t else ""
    p=re.search(r'https://cdn\.freesound\.org/previews/\d+/\d+_\d+-hq\.mp3',h)
    if not p: print("noprev",sid); continue
    open(f"raw/{sid}.mp3","wb").write(get(p.group(0),True))
    meta[sid]={"user":urllib.parse.unquote(user) if False else user,"title":title,"license":lic,"page":f"https://freesound.org/people/{user}/sounds/{sid}/","preview":p.group(0)}
    print(sid,lic,title)
json.dump(meta,open("meta.json","w"),indent=1)
