"""Build airlines.json from airlines.tsv (code, name, region)."""
import json,sys
rows=[l.rstrip("\n").split("\t") for l in open(sys.argv[1],encoding="utf8") if l.strip()]
json.dump([dict(Code=c,Name=n,Region=r) for c,n,r in rows],open(sys.argv[2],"w",encoding="utf8"),ensure_ascii=False,indent=0)
