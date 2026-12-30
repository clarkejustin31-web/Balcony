import json,sys,re
sys.argv=['x','/dev/null']
exec(open('free_films.py').read().split('if __name__')[0])
have=json.load(open('films.json')); ids={f['id'] for f in have}
fixed={"D.O.A.":("tt0042369",1949),"Father's Little Dividend":("tt0043526",1951),"Gulliver's Travels":("tt0031397",1939),"A Trip to the Moon":("tt0000417",1902),"The Great Train Robbery":("tt0000439",1903),"Hell's Angels":("tt0020960",1930),"Big Buck Bunny":("tt1254207",2008),"Sintel":("tt1727587",2010),"Tears of Steel":("tt2285752",2012),"Elephants Dream":("tt0807840",2006),"Raja Harishchandra":("tt0002463",1913)}
pd=get('https://caching.stremio.net/publicdomainmovies.now.sh/catalog/movie/publicdomainmovies.json')['metas']
miss=[(m['name'],int(re.search(r'\d{4}',str(m.get('releaseInfo'))).group()),PD,m['id']) for m in pd if m['id'] not in ids]
print('pd add-on films',len(pd),'missing',len(miss),[m[:2] for m in miss])
todo=[(t,y,CC if y>=2000 else PD,i) for t,(i,y) in fixed.items()]+[m for m in miss if m[0] not in fixed]
table={}
_imdb=imdb
def imdb(title,year): return (table[(title,year)],title,year)
_get=get
def get(url,timeout=30):
    d=_get(url,timeout)
    if 'advancedsearch' in url and 'response' not in d:
        return {'response':{'docs':[]}}
    return d
def items(title,year):
    t=re.sub(r"[^A-Za-z0-9 ]"," ",title.replace(".","").replace("'s","s")); 
    out=[]
    for q in (f'title:"{title}"', "title:(%s)"%" AND ".join(w for w in t.split() if w.lower() not in("the","of","and","a"))):
        p=urllib.parse.urlencode([("q",f"({q}) AND mediatype:movies"),("rows","40"),("output","json"),("sort[]","downloads desc")]+[("fl[]",f) for f in("identifier","title","year","downloads","collection","licenseurl")])
        out+=get("https://archive.org/advancedsearch.php?"+p)["response"]["docs"]
    s=set(); return [d for d in out if not(d["identifier"] in s or s.add(d["identifier"]))]
for t,y,r,i in todo: table[(t,y)]=i
res=[]
with ThreadPoolExecutor(8) as ex:
    for r in ex.map(work,[(t,y,r) for t,y,r,_ in todo]):
        print(("-- "+r["title"]+": "+r["fail"]) if "fail" in r else f"ok {r['title']} {r['year']} {r['id']} {r['w']}x{r['h']} {r['bytes']//1048576}MB {r['minutes']}m {r['item']} / {r['file']}",flush=True)
        if "fail" not in r and r["id"] not in ids: ids.add(r["id"]); res.append(r)
json.dump(have+res,open('films2.json','w'),indent=1,ensure_ascii=False); print(len(have)+len(res))
