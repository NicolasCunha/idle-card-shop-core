"""Builds a collection pack (docs/sdd/collection-packs.md) from a collection
JSON and its image folder:

    python tools/make_collection_pack.py <collection.json> <out dir> [--images <dir>] [--foil-rects <foil_rects.json>]

Writes <out dir>/<id>.zip with collections/<id>.json, images/<id>/<file> (the
paths the JSON's "image" fields use) and, when --foil-rects has the collection,
collections/<id>.foil.json. Images are stored, not compressed (JPGs do not
shrink). Prints the file name, size and SHA-256 as one JSON line, for catalogs.
"""
import argparse, hashlib, json, os, sys, zipfile

ap = argparse.ArgumentParser()
ap.add_argument("collection")
ap.add_argument("out")
ap.add_argument("--images", help="image folder (default: images/<id> next to the JSON)")
ap.add_argument("--foil-rects")
a = ap.parse_args()

with open(a.collection, encoding="utf-8") as f:
    raw = json.load(f)
cid = str(raw["id"])
images = a.images or os.path.join(os.path.dirname(os.path.abspath(a.collection)), "images", cid)
os.makedirs(a.out, exist_ok=True)
out = os.path.join(a.out, cid + ".zip")
missing = 0
with zipfile.ZipFile(out, "w", zipfile.ZIP_STORED) as z:
    z.writestr("collections/%s.json" % cid, json.dumps(raw, ensure_ascii=False, indent=1))
    if a.foil_rects:
        with open(a.foil_rects, encoding="utf-8") as f:
            rects = json.load(f).get(cid)
        if rects:
            z.writestr("collections/%s.foil.json" % cid, json.dumps(rects))
    for c in raw.get("cards", []):
        img = c.get("image")
        if not img:
            continue
        src = os.path.join(images, os.path.basename(img))
        if os.path.exists(src):
            z.write(src, img)
        else:
            missing += 1
h = hashlib.sha256()
with open(out, "rb") as f:
    for b in iter(lambda: f.read(1 << 20), b""):
        h.update(b)
print(json.dumps({"id": cid, "name": raw.get("name", cid), "file": cid + ".zip",
                  "size": os.path.getsize(out), "sha256": h.hexdigest(), "missingImages": missing}))
sys.exit(1 if missing else 0)
