# Second pass: keep only well-known public-domain or Creative Commons films, and only from copies that
# are not ripped releases (no release-group names, no Blu-ray/web rips), preferring the Archive's own film collections.
import json,sys,re
sys.argv=['x','/dev/null']
exec(open('free_films.py').read().split('if __name__')[0].replace('6_500_000_000','2_600_000_000'))
DROP={"Five Came Back","The Ghost Train","McLintock!","The Scarlet Pimpernel","Raja Harishchandra","Shiraz","A Throw of Dice"}
EXTRA=[("Häxan",1922,PD),("His Musical Career",1914,PD),("One Week",1920,PD),("The Black Pirate",1926,PD),("The Blacksmith",1922,PD),("The Paleface",1922,PD),("Beyond Tomorrow",1940,PD)]
known={f['title'].lower():(f['id'],f['year']) for f in json.load(open('films2.json'))}
fixed={"D.O.A.":("tt0042369",1949),"Father's Little Dividend":("tt0043526",1951),"Gulliver's Travels":("tt0031397",1939),"A Trip to the Moon":("tt0000417",1902),"The Great Train Robbery":("tt0000439",1903),"Hell's Angels":("tt0020960",1930),"Big Buck Bunny":("tt1254207",2008),"Sintel":("tt1727587",2010),"Tears of Steel":("tt2285752",2012),"Elephants Dream":("tt0807840",2006),"Häxan":("tt0013257",1922),"One Week":("tt0011541",1920)}
CURATED={"feature_films","silent_films","SciFi_Horror","Film_Noir","film_noir","Comedy_Films","classic_cartoons","moviesandfilms","prelinger","more_animation","animationandcartoons","silenthalloffame","publicdomainmovies","short_format_films","vintage_cartoons","opensource_movies_curated"}
RIP=re.compile(r"yts|yify|rarbg|x26[45]|h\.?26[45]|blu-?\.?ray|b[dr]rip|web-?(rip|dl)|hdrip|dvdrip|dvd-?rip|hdtv|remux|criterion|kino|eureka|masters? of cinema|restor|remaster|4k|uhd|colori|galaxy|ettv|eztv|zomboo|lama|psa\b|tgx|tmdb|score by|new score|soundtrack|sub(bed|titulad)|legendad|dublad|vose|rifftrax|mst3k",re.I)
_imdb=imdb
def imdb(title,year):
    if title in fixed: return (fixed[title][0],title,fixed[title][1])
    return _imdb(title,year)
_get=get
def get(url,timeout=30):
    d=_get(url,timeout)
    if 'advancedsearch' in url and 'response' not in d: return {'response':{'docs':[]}}
    if 'archive.org/metadata/' in url:
        md=d.get('metadata') or {}
        blob=" ".join(str(md.get(k) or '') for k in('identifier','title','subject'))
        col=md.get('collection') or []; col=[col] if isinstance(col,str) else col
        lic=str(md.get('licenseurl') or '')
        ok=('publicdomain' in lic or 'creativecommons.org' in lic or bool(CURATED&set(col)))
        if RIP.search(blob) or not ok: d['files']=[]
        else: d['files']=[f for f in d.get('files') or [] if not RIP.search(f['name'])]
    return d
def items(title,year):
    t=re.sub(r"[^A-Za-z0-9 ]"," ",unicodedata.normalize("NFKD",title).encode("ascii","ignore").decode().replace(".","").replace("'s","s"))
    words=" AND ".join(w for w in t.split() if w.lower() not in("the","of","and","a"))
    out=[]
    for q in (f'(title:"{title}" OR title:({words})) AND (licenseurl:*publicdomain* OR licenseurl:*creativecommons* OR collection:(feature_films OR silent_films OR SciFi_Horror OR Film_Noir OR Comedy_Films))',):
        p=urllib.parse.urlencode([("q",f"({q}) AND mediatype:movies"),("rows","60"),("output","json"),("sort[]","downloads desc")]+[("fl[]",f) for f in("identifier","title","year","downloads","collection","licenseurl")])
        out+=[d for d in get("https://archive.org/advancedsearch.php?"+p)["response"]["docs"] if not RIP.search(d["identifier"]+" "+str(d.get("title")))]
    need=[w for w in re.findall(r"[a-z0-9]+",t.lower()) if w not in("the","of","and","a")]
    def right(d):
        n=unicodedata.normalize("NFKD",str(d.get("title"))).encode("ascii","ignore").decode().lower()
        ys=[int(y) for y in re.findall(r"(?:19|20)\d\d",n+" "+str(d.get("identifier")))]
        w=re.findall(r"[a-z0-9]+",n)
        return all(x in w for x in need) and all(abs(y-year)<=1 or y>=2005 for y in ys) and len([x for x in w if x not in need and not x.isdigit() and x not in("the","of","and","a","full","movie","film","hd","silent","in","with","high","quality")])<=6
    out=[d for d in out if right(d)]
    s=set(); return [d for d in out if not(d["identifier"] in s or s.add(d["identifier"]))]
WANT={'The Cabinet of Dr. Caligari','The Kid','Rain','Dressed to Kill','Sherlock Holmes and the Secret Weapon','Häxan','Sita Sings the Blues','The Fast and the Furious','Intolerance'}
todo=[f for f in FILMS+EXTRA if f[0] in WANT]
out=[];ids=set()
with ThreadPoolExecutor(8) as ex:
    for r in ex.map(work,todo):
        print(("-- "+r["title"]+": "+r["fail"]) if "fail" in r else f"ok {r['title']} {r['year']} {r['id']} {r['w']}x{r['h']} {r['bytes']//1048576}MB {r['minutes']}m {r['item']} / {r['file']}",flush=True)
        if "fail" not in r and r["id"] not in ids: ids.add(r["id"]); out.append(r)
json.dump(out,open('films4.json','w'),indent=1,ensure_ascii=False); print(len(out),'kept')
