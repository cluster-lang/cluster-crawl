# `cluster-crawl` v2.0.0

> **Status:** This project is under active development — new features will be continuously added over time, and it is **ready for testing and real-world use**.

A fast, zero-dependency, pure-Cluster **Broken Link, CSS/Image, Sitemap, `robots.txt` & SEO Graph Auditor** for static websites (`cluster-ssg`, Hugo, Jekyll, Astro `dist/` folders) compiled into a single **139 KB** native binary.

---

## Features

- **Broken Internal Links & Clean URLs:** Verifies `<a href>`, `<link href>`, `<script src>`, `<img src>`, `<video>`/`<audio>`/`<source>`, and `og:image` local paths, resolving `/about/` → `about/index.html`, `/about` → `about.html`, and `../` relative paths.
- **Same-Page & Cross-Page `#anchor` Verification:** Checks both `#id` and `/about/#team` against `id="..."` attributes on the target page.
- **`srcset` & CSS `url(...)` Auditing:** Parses responsive `srcset` candidates and CSS `url(...)` references for broken files and oversized assets (`--max-img-kb`).
- **Site-Wide SEO Graph:** Detects **orphan pages** (zero incoming internal links), **duplicate `<title>`** / **`<meta name="description">`** across pages, `noindex` meta tags, invalid JSON-LD (`<script type="application/ld+json">`), missing `<h1>`/`<html lang>`/`canonical`/`viewport`/`og:*` tags.
- **`sitemap.xml` & `robots.txt` Audit:** Verifies every `<loc>` in `sitemap.xml` exists on disk and warns on `Disallow: /` in `robots.txt`.
- **Ignore Rules & Live External Check:** Supports repeatable `--ignore <pattern>`, `.crawlignore` files, `--external`, and `--check-external`.
- **CI/CD & Dashboards:** Emits terminal reports, structured `--json`, or standalone `--html` visual dashboards; supports `--strict` and an interactive wizard.

---

## Quick Start

```bash
# Build
cl build src/main.cl --llvm -O2 -o bin/cluster-crawl

# Audit a static site
./bin/cluster-crawl examples/clean_site --strict

# Generate JSON + HTML dashboard with custom image size limit and ignore rules
./bin/cluster-crawl dist/ --max-img-kb 200 --ignore "/cdn-cgi/" --json --html audit.html

# Verify external links live as well
./bin/cluster-crawl dist/ --check-external
```

---

## Tests & Benchmarks

Run the full test suite:
```bash
bash tests/run_all.sh
```

See [benchmark.md](benchmark.md) for speed, wake-up time, and feature comparisons against Python, `lychee` (Rust), `linkinator` (Node.js), and `htmltest` (Go).

---

## License

Non-Commercial License — see [LICENSE](LICENSE). For commercial licensing, contact `zk-mohammad@proton.me`.
