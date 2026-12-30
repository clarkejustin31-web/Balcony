import json,sys,re
sys.argv=['x','/dev/null']
exec(open('free_films.py').read().split('if __name__')[0])
def try_items(ids,iid,title,year,mins,genres,rating):
    best=None
    for i in ids:
        try: md=get('https://archive.org/metadata/'+i)
        except Exception as e: continue
        for f in md.get('files') or []:
            n=f['name'].lower(); size=int(f.get('size') or 0)
            if n.endswith(('.mp4','.m4v')) and 60e6<size<2.6e9:
                try: p=probe(f"https://archive.org/download/{i}/{urllib.parse.quote(f['name'])}")
                except Exception: continue
                v=next((s for s in p.get('streams',[]) if s['codec_type']=='video'),None); a=next((s for s in p.get('streams',[]) if s['codec_type']=='audio'),None); d=float((p.get('format') or {}).get('duration') or 0)/60
                if v and v['codec_name']=='h264' and .72*mins<d<1.35*mins and v['height']>=360 and (best is None or v['height']>best['h']): best=dict(id=iid,title=title,year=year,item=i,file=f['name'],w=v['width'],h=v['height'],bytes=size,minutes=round(d),rights='Public domain',genres=genres,rating=rating,audio=a and a['codec_name'])
    return best
def find(q,year,must):
    p=urllib.parse.urlencode([("q",q+" AND mediatype:movies"),("rows","60"),("output","json"),("sort[]","downloads desc")]+[("fl[]",f) for f in("identifier","title","year","licenseurl","collection")])
    return [d['identifier'] for d in get("https://archive.org/advancedsearch.php?"+p)["response"]["docs"] if must(str(d.get('title')).lower()) and not re.search(r'yts|rarbg|x264|blu-?ray|restor|remaster|kino|criterion|color|commentary|review|trailer|clip',(d['identifier']+str(d.get('title'))).lower())]
kid=find('title:(kid) AND (title:(chaplin) OR creator:(chaplin) OR description:(chaplin)) AND title:(kid)',1921,lambda t:re.search(r'\bthe kid\b',t) and 'auto' not in t)[:14]
cal=['DasKabinettdesDoktorCaligariTheCabinetofDrCaligari']+find('title:(caligari)',1920,lambda t:'caligari' in t and 'spanish' not in t)[:14]
print(kid,cal[:6])
A=try_items(kid,'tt0012349','The Kid',1921,68,["Comedy","Drama","Family"],'8.2'); B=try_items(cal,'tt0010323','The Cabinet of Dr. Caligari',1920,76,["Horror","Mystery","Thriller"],'8.0')
print(A and (A['item'],A['file'],A['h'],A['bytes']//2**20,A['minutes'])); print(B and (B['item'],B['file'],B['h'],B['bytes']//2**20,B['minutes']))
base={f['id']:f for f in json.load(open('films3.json'))}
for f in json.load(open('films4.json')):
    if f['title'] in('Dressed to Kill','Sherlock Holmes and the Secret Weapon','The Fast and the Furious','Rain','Sita Sings the Blues','Häxan'): base[f['id']]=f
for k in('tt0010323','tt0012349','tt0006864','tt0051744'): base.pop(k,None)
for x in(A,B):
    if x: base[x['id']]=x
out=[]
def art(f):
    ok={}
    for k in('poster','background','logo'):
        try:
            with urllib.request.urlopen(urllib.request.Request(f"https://images.metahub.space/{k}/medium/{f['id']}/img",headers=UA),timeout=25) as r: ok[k]=r.status==200 and len(r.read(4000))>1000
        except Exception: ok[k]=False
    return f,ok
with ThreadPoolExecutor(12) as ex:
    for f,ok in ex.map(art,base.values()):
        if not ok['poster']: print('no poster',f['title']); continue
        out.append({**{k:f[k] for k in('id','title','year','item','file','h','bytes','minutes','rights','genres','rating')},'art':ok['background'],'logo':ok['logo']})
# best known first, so the row opens strong
def rank(f):
    return (-(float(f['rating'] or 0))*1.0 - (1.2 if f['h']>=700 else 0) - (0.6 if f['art'] else 0))
out.sort(key=rank)
json.dump(out,open('/home/claude/balcony/app/Balcony/Resources/free-films.json','w'),ensure_ascii=False,indent=0)
print(len(out),'films;',sum(f['h']>=700 for f in out),'HD;',sum(not f['art'] for f in out),'without backdrop;',sum(not f['logo'] for f in out),'without logo'); print([f['title'] for f in out[:14]])
