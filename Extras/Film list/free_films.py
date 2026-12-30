"""Builds the verified free-film list bundled in the app.

For each title: IMDb id from the catalogue (title + year must match), then the
best Internet Archive item, then ffprobe on the actual file. Only files an
iPhone can play (H.264 + AAC/MP3 in MP4) with a sane running time are kept.
"""
import json, re, subprocess, sys, unicodedata, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor

UA = {"User-Agent": "BalconyApp/1.0 (free film list builder)"}

# (title, year, why it is free to share)
PD = "Public domain"
CC = "Creative Commons"
FILMS = [
 ("Night of the Living Dead",1968,PD),("His Girl Friday",1940,PD),("Charade",1963,PD),
 ("House on Haunted Hill",1959,PD),("The Little Shop of Horrors",1960,PD),("Carnival of Souls",1962,PD),
 ("The Last Man on Earth",1964,PD),("D.O.A.",1949,PD),("Detour",1945,PD),("The Stranger",1946,PD),
 ("Scarlet Street",1945,PD),("My Man Godfrey",1936,PD),("Meet John Doe",1941,PD),("Penny Serenade",1941,PD),
 ("A Star Is Born",1937,PD),("Nothing Sacred",1937,PD),("Royal Wedding",1951,PD),("Father's Little Dividend",1951,PD),
 ("The Last Time I Saw Paris",1954,PD),("Suddenly",1954,PD),("Beat the Devil",1953,PD),("The Hitch-Hiker",1953,PD),
 ("Kansas City Confidential",1952,PD),("Gulliver's Travels",1939,PD),("The General",1926,PD),("Nosferatu",1922,PD),
 ("The Cabinet of Dr. Caligari",1920,PD),("Metropolis",1927,PD),("The Phantom of the Opera",1925,PD),
 ("The Lost World",1925,PD),("Sherlock Jr.",1924,PD),("Safety Last!",1923,PD),("The Kid",1921,PD),("The Gold Rush",1925,PD),
 ("Battleship Potemkin",1925,PD),("A Trip to the Moon",1902,PD),("The Great Train Robbery",1903,PD),
 ("Dr. Jekyll and Mr. Hyde",1920,PD),("The Hunchback of Notre Dame",1923,PD),("Man with a Movie Camera",1929,PD),
 ("Sunrise: A Song of Two Humans",1927,PD),("The Passion of Joan of Arc",1928,PD),("Wings",1927,PD),
 ("Steamboat Bill, Jr.",1928,PD),("Our Hospitality",1923,PD),("The Navigator",1924,PD),("Seven Chances",1925,PD),
 ("The Thief of Bagdad",1924,PD),("The Mark of Zorro",1920,PD),("Robin Hood",1922,PD),("Intolerance",1916,PD),
 ("White Zombie",1932,PD),("The Vampire Bat",1933,PD),("The Most Dangerous Game",1932,PD),("Dementia 13",1963,PD),
 ("The Terror",1963,PD),("A Bucket of Blood",1959,PD),("The Killer Shrews",1959,PD),("The Giant Gila Monster",1959,PD),
 ("Teenagers from Outer Space",1959,PD),("The Brain That Wouldn't Die",1962,PD),("Attack of the Giant Leeches",1959,PD),
 ("The Devil Bat",1940,PD),("The Corpse Vanishes",1942,PD),("Santa Claus Conquers the Martians",1964,PD),
 ("McLintock!",1963,PD),("Angel and the Badman",1947,PD),("The Outlaw",1943,PD),("One-Eyed Jacks",1961,PD),
 ("Cyrano de Bergerac",1950,PD),("The Strange Love of Martha Ivers",1946,PD),("Too Late for Tears",1949,PD),
 ("Quicksand",1950,PD),("Impact",1949,PD),("The Man with the Golden Arm",1955,PD),("The Snows of Kilimanjaro",1952,PD),
 ("Love Affair",1939,PD),("Life with Father",1947,PD),("Till the Clouds Roll By",1946,PD),("Second Chorus",1940,PD),
 ("The Inspector General",1949,PD),("Road to Bali",1952,PD),("My Favorite Brunette",1947,PD),("Africa Screams",1949,PD),
 ("The Flying Deuces",1939,PD),("Topper Returns",1941,PD),("The Little Princess",1939,PD),("Jungle Book",1942,PD),
 ("Dressed to Kill",1946,PD),("Sherlock Holmes and the Secret Weapon",1942,PD),("The Woman in Green",1945,PD),
 ("Terror by Night",1946,PD),("Horror Express",1972,PD),("Blood on the Sun",1945,PD),("The Red House",1947,PD),
 ("The Big Combo",1955,PD),("He Walked by Night",1948,PD),("The Amazing Mr. X",1948,PD),("Woman on the Run",1950,PD),
 ("The Bat",1959,PD),("The Ape Man",1943,PD),("Killers from Space",1954,PD),("The Fast and the Furious",1954,PD),
 ("Hell's Angels",1930,PD),("The Ghost Train",1941,PD),("Vengeance Valley",1951,PD),("Rain",1932,PD),
 ("A Farewell to Arms",1932,PD),("Of Human Bondage",1934,PD),("The Scarlet Pimpernel",1934,PD),("Algiers",1938,PD),
 ("Abraham Lincoln",1930,PD),("The Front Page",1931,PD),("Svengali",1931,PD),("Dishonored Lady",1947,PD),
 ("Eternally Yours",1939,PD),("The Southerner",1945,PD),("Made for Each Other",1939,PD),("Pot o' Gold",1941,PD),
 ("The Jackie Robinson Story",1950,PD),("Captain Kidd",1945,PD),("Five Came Back",1939,PD),("Sita Sings the Blues",2008,CC),
 ("Big Buck Bunny",2008,CC),("Sintel",2010,CC),("Tears of Steel",2012,CC),("Elephants Dream",2006,CC),
 ("Raja Harishchandra",1913,PD),("A Throw of Dice",1929,PD),("Shiraz",1928,PD),
]

def get(url, timeout=30):
    for i in range(3):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=timeout) as r:
                return json.load(r)
        except Exception as e:
            err = e
    raise err

def norm(s):
    s = unicodedata.normalize("NFKD", s).encode("ascii", "ignore").decode().lower()
    s = re.sub(r"^(the|a|an) ", "", s.replace("&", "and"))
    return re.sub(r"[^a-z0-9]+", "", s)

def imdb(title, year):
    q = urllib.parse.quote(title)
    metas = get(f"https://v3-cinemeta.strem.io/catalog/movie/top/search={q}.json").get("metas") or []
    best = None
    for m in metas:
        y = re.search(r"\d{4}", str(m.get("releaseInfo") or m.get("year") or ""))
        if not y or abs(int(y.group()) - year) > 1: continue
        a, b = norm(m["name"]), norm(title)
        if a == b: return m["id"], m["name"], int(y.group())
        if (a in b or b in a) and best is None: best = (m["id"], m["name"], int(y.group()))
    return best

def items(title, year):
    words = " AND ".join(f"title:({w})" for w in re.findall(r"[A-Za-z0-9']{2,}", title.replace("'", " ")) if w.lower() not in ("the","of","and","in","on","to","mr","dr","jr"))
    q = f"({words}) AND mediatype:movies"
    p = urllib.parse.urlencode([("q", q), ("rows", "40"), ("output", "json"), ("sort[]", "downloads desc")] + [("fl[]", f) for f in ("identifier","title","year","downloads","collection","licenseurl","runtime")])
    return get("https://archive.org/advancedsearch.php?" + p)["response"]["docs"]

def probe(url):
    out = subprocess.run(["ffprobe","-v","error","-rw_timeout","40000000","-user_agent",UA["User-Agent"],"-show_entries",
        "stream=codec_type,codec_name,width,height,pix_fmt:format=duration,size,bit_rate","-of","json",url],capture_output=True,text=True,timeout=90)
    return json.loads(out.stdout or "{}")

def work(film):
    title, year, right = film
    try:
        hit = imdb(title, year)
        if not hit: return {"title": title, "year": year, "fail": "no catalogue match"}
        iid, name, cy = hit
        meta = get(f"https://v3-cinemeta.strem.io/meta/movie/{iid}.json").get("meta") or {}
        want = int((re.search(r"\d+", str(meta.get("runtime") or "")) or [0])[0] or 0)
        cands = []
        for d in items(title, year):
            t = d.get("title"); t = t[0] if isinstance(t, list) else str(t)
            nt, n = norm(re.sub(r"\(.*?\)|\[.*?\]", "", t)), norm(title)
            exact = nt == n or nt == n + str(year) or nt == n + str(cy)
            if not exact and n not in norm(t): continue
            col = d.get("collection") or []; col = [col] if isinstance(col, str) else col
            y = str(d.get("year") or "")
            if y[:4].isdigit() and abs(int(y[:4]) - year) > 2: continue
            low = t.lower()
            if any(w in low for w in ("trailer","review","commentary","riff","mst3k","clip","scene","radio","soundtrack","colorized","colourized","rifftrax","reaction","dubbed","svengoolie")): continue
            score = (4 if exact else 0) + (3 if "feature_films" in col else 0) + (2 if "publicdomain" in str(d.get("licenseurl")) else 0) + (1 if y[:4] == str(year) else 0) + (1 if ("SciFi_Horror" in col or "Film_Noir" in col or "silent_films" in col or "Comedy_Films" in col) else 0) + min(int(d.get("downloads") or 0) / 200000, 2)
            cands.append((score, d["identifier"]))
        cands.sort(reverse=True)
        best = None
        for score, ident in cands[:7]:
            try: md = get(f"https://archive.org/metadata/{ident}")
            except Exception: continue
            if md.get("is_dark") or (md.get("metadata") or {}).get("access-restricted-item") == "true": continue
            files = md.get("files") or []
            mp4 = [f for f in files if f["name"].lower().endswith((".mp4", ".m4v")) and f.get("private") != "true"]
            opts = []
            for f in mp4:
                size = int(f.get("size") or 0); h = int(float(f.get("height") or 0) or 0)
                L = f.get("length") or "0"
                try: sec = float(L) if ":" not in L else sum(float(x) * 60**i for i, x in enumerate(reversed(L.split(":"))))
                except ValueError: sec = 0
                if want and sec and not (0.72 * want * 60 <= sec <= 1.35 * want * 60): continue
                if size > 6_500_000_000 or size < 8_000_000: continue
                opts.append((min(h, 1080), -size, f, sec))
            opts.sort(key=lambda o: (o[0], o[1]), reverse=True)
            for h, _, f, sec in opts[:3]:
                url = f"https://archive.org/download/{ident}/{urllib.parse.quote(f['name'])}"
                try: p = probe(url)
                except Exception: continue
                v = next((s for s in p.get("streams", []) if s["codec_type"] == "video"), None)
                a = next((s for s in p.get("streams", []) if s["codec_type"] == "audio"), None)
                dur = float((p.get("format") or {}).get("duration") or 0)
                if not v or v["codec_name"] not in ("h264","hevc") or v.get("pix_fmt") not in ("yuv420p","yuvj420p","yuv420p10le"): continue
                if v["codec_name"] == "h264" and v.get("pix_fmt") == "yuv420p10le": continue
                if a and a["codec_name"] not in ("aac","mp3","ac3","eac3"): continue
                if want and not (0.72 * want * 60 <= dur <= 1.35 * want * 60): continue
                if not a and year > 1930: continue
                rate = int(f.get("size") or 0) * 8 / max(dur, 1)
                q = (v["height"] >= 700, v["height"] >= 460, score)
                cand = dict(id=iid, title=meta.get("name") or name, year=cy, item=ident, file=f["name"], w=v["width"], h=v["height"],
                            bytes=int(f.get("size") or 0), minutes=round(dur / 60), rights=right, genres=(meta.get("genres") or [])[:3],
                            rating=meta.get("imdbRating"), kbps=round(rate / 1000), audio=a["codec_name"] if a else None)
                if best is None or q > best[0]: best = (q, cand)
                break
            if best and best[0][0]: break
        return best[1] if best else {"title": title, "year": year, "id": iid, "fail": f"no playable file in {len(cands)} items"}
    except Exception as e:
        return {"title": title, "year": year, "fail": repr(e)[:160]}

if __name__ == "__main__":
    out, bad = [], []
    with ThreadPoolExecutor(8) as ex:
        for r in ex.map(work, FILMS):
            (bad if "fail" in r else out).append(r)
            print(("-- " + r["title"] + ": " + r["fail"]) if "fail" in r else f"ok {r['title']} {r['year']} {r['id']} {r['w']}x{r['h']} {r['bytes']//1048576}MB {r['minutes']}m {r['item']}", flush=True)
    seen, uniq = set(), []
    for r in out:
        if r["id"] not in seen: seen.add(r["id"]); uniq.append(r)
    json.dump(uniq, open(sys.argv[1], "w"), indent=1, ensure_ascii=False)
    print(len(uniq), "films kept,", len(bad), "dropped")
