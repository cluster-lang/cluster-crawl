#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/bin/cluster-crawl"
CLIL="$ROOT/bin/cluster-crawl-clil"
OUT="$ROOT/tests/out"
rm -rf "$OUT"
mkdir -p "$OUT" "$ROOT/examples/broken_site/img"

python3 -c "open('$ROOT/examples/broken_site/img/banner.jpg','wb').write(b'\xff\xd8\xff' + b'A'*10240)"

echo "=== 1. Help & Version ==="
"$BIN" --help | grep -q "cluster-crawl v2.0.0"
"$BIN" --version | grep -q "cluster-crawl 2.0.0"

echo "=== 2. Clean Site Audit (cross-page #team, --strict, --json, --external) ==="
"$BIN" "$ROOT/examples/clean_site" --strict --external -o "$OUT/clean.txt"
grep -q "Errors:         0" "$OUT/clean.txt"
grep -q "https://github.com/cluster-lang" "$OUT/clean.txt"
"$BIN" "$ROOT/examples/clean_site" --json --external | python3 -c "import sys,json; r=json.load(sys.stdin); assert r['errors']==0 and r['warnings']==0 and r['pages_scanned']==2 and r['sitemap_urls']==2"

echo "=== 3. Broken Site Audit (links, anchors, srcset, CSS url(), orphan, robots.txt, JSON-LD, SEO) ==="
SITE2="$OUT/adv_broken"
mkdir -p "$SITE2/css" "$SITE2/img"
cp "$ROOT/examples/broken_site/img/banner.jpg" "$SITE2/img/banner.jpg"
cat > "$SITE2/css/app.css" <<'CSS'
.hero { background: url("../img/missing_bg.png"); }
CSS
cat > "$SITE2/robots.txt" <<'ROB'
User-agent: *
Disallow: /
ROB
cat > "$SITE2/index.html" <<'HTML'
<!DOCTYPE html>
<html>
<head>
  <title>Dup Title</title>
  <meta name="robots" content="noindex">
  <link rel="stylesheet" href="/css/app.css">
  <script type="application/ld+json">not json</script>
</head>
<body>
  <h1>Main</h1>
  <a href="/orphan.html#missing_id">Bad Cross Anchor</a>
  <a href="#bad_local">Bad Local Anchor</a>
  <img src="/img/banner.jpg" srcset="/img/banner.jpg 1x, /img/missing_2x.webp 2x">
</body>
</html>
HTML
cat > "$SITE2/orphan.html" <<'HTML'
<!DOCTYPE html><html lang="en"><head><title>Dup Title</title></head><body><h1>Orphan</h1></body></html>
HTML
cat > "$SITE2/unused.html" <<'HTML'
<!DOCTYPE html><html lang="en"><head><title>Unused</title></head><body><h1>Unused</h1></body></html>
HTML

if "$BIN" "$SITE2" --max-img-kb 5 --json --html "$OUT/report.html" > "$OUT/broken.json"; then
  echo "Expected adv_broken to exit 1"; exit 1
fi
python3 - <<PY
import json
r = json.load(open("$OUT/broken.json"))
cats = {i["category"] for i in r["issues"]}
msgs = "\n".join(i["message"] for i in r["issues"])
print("Detected categories:", sorted(cats))
assert "broken-link" in cats
assert "broken-anchor" in cats
assert "missing-alt" in cats
assert "oversized-image" in cats
assert "orphan-page" in cats
assert "seo" in cats
assert "CSS url()" in msgs
assert "srcset URL" in msgs
assert "cross-page anchor" in msgs
assert "noindex" in msgs
assert "JSON-LD" in msgs
assert "duplicate <title>" in msgs
assert "robots.txt blocks" in msgs
PY
grep -q "cluster-crawl Audit Report" "$OUT/report.html"

echo "=== 4. --ignore flag ==="
"$BIN" "$SITE2" --ignore "missing_bg.png" --ignore "missing_2x.webp" --ignore "missing_id" --ignore "bad_local" --json > "$OUT/ignored.json" || true
python3 -c "import json; r=json.load(open('$OUT/ignored.json')); assert 'CSS url()' not in str(r['issues']) and 'srcset URL' not in str(r['issues'])"

echo "=== 5. CL-IL Parity & Interactive Wizard ==="
"$CLIL" "$ROOT/examples/clean_site" --json -o "$OUT/clil.json"
"$BIN" "$ROOT/examples/clean_site" --json -o "$OUT/llvm.json"
cmp -s "$OUT/clil.json" "$OUT/llvm.json"
printf "%s\n250\njson\n" "$ROOT/examples/clean_site" | "$BIN" | grep -q '"errors":0'

echo ""
echo "ALL CLUSTER-CRAWL v2.0.0 TESTS PASSED!"
