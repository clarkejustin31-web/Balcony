# Silent films: modern restorations carry new, protected music. Use only the Archive's older standard-definition copies, or leave the film out.
import json,sys,re
sys.argv=['x','/dev/null']
exec(open('free_films.py').read().split('if __name__')[0])
P='/home/claude/balcony/app/Balcony/Resources/free-films.json'
films=json.load(open(P))
BAD=re.compile(r'yts|rarbg|x26[45]|blu-?\.?ray|restor|remaster|kino|criterion|eureka|masters|colou?r|commentary|review|trailer|clip|score|music by|soundtrack|1080|720p|\bhd\b|spanish|pretenders|scored',re.I)
def redo(f):
    if not(f['year']<=1929 and (f['h']>=600 or BAD.search(f['item']+' '+f['file']))): return f,None
    words=" AND ".join(w for w in re.sub(r"[^A-Za-z0-9 ]"," ",f['title'].replace('.','')).split() if w.lower() not in('the','of','and','a','to','with'))
    p=urllib.parse.urlencode([("q",f"title:({words}) AND mediatype:movies AND collection:(feature_films OR silent_films OR SciFi_Horror OR Comedy_Films OR silenthalloffame OR moviesandfilms)"),("rows","40"),("output","json"),("sort[]","downloads desc")]+[("fl[]",x) for x in("identifier","title","year")])
    need=[w.lower() for w in words.split(' AND ')]
    try: docs=get("https://archive.org/advancedsearch.php?"+p)["response"]["docs"]
    except Exception as e: return f,'search '+repr(e)[:60]
    for d in docs:
        t=str(d.get('title')).lower(); w=re.findall(r'[a-z0-9]+',t.replace('.',''))
        if BAD.search(d['identifier']+' '+t) or not all(n in w for n in need) or len([x for x in w if x not in need and not x.isdigit() and x not in('the','of','and','a','to','film','movie','silent','full','1080p')])>4: continue
        ys=[int(y) for y in re.findall(r'(?:19)\d\d',t+' '+d['identifier'])]
        if any(abs(y-f['year'])>2 for y in ys): continue
        try: md=get('https://archive.org/metadata/'+d['identifier'])
        except Exception: continue
        if BAD.search(str((md.get('metadata') or {}).get('description'))[:1500].replace('color','').replace('review','')) and 'score' in str((md.get('metadata') or {}).get('description')).lower(): continue
        c=[x for x in md.get('files') or [] if x['name'].lower().endswith(('.mp4','.m4v')) and 40e6<int(x.get('size') or 0)<2.2e9 and not BAD.search(x['name'])]
        for x in sorted(c,key=lambda x:-int(x.get('size') or 0))[:3]:
            u=f"https://archive.org/download/{d['identifier']}/{urllib.parse.quote(x['name'])}"
            try: q=probe(u)
            except Exception: continue
            v=next((s for s in q.get('streams',[]) if s['codec_type']=='video'),None); m=float((q.get('format') or {}).get('duration') or 0)/60
            if v and v['codec_name']=='h264' and 360<=v['height']<600 and .6*f['minutes']<m<1.5*f['minutes']:
                return {**f,'item':d['identifier'],'file':x['name'],'h':v['height'],'bytes':int(x['size']),'minutes':round(m)},'swapped'
    return None,'left out'
out=[]
with ThreadPoolExecutor(8) as ex:
    for f,(g,why) in zip(films,ex.map(redo,films)):
        if why: print(why,'|',f['title'],f['year'],'|',f"{g['item']} / {g['file']} {g['h']}p {g['bytes']//2**20}MB {g['minutes']}m" if g else '')
        if g: out.append(g)
json.dump(out,open(P,'w'),ensure_ascii=False,indent=0); print(len(out),'films')
