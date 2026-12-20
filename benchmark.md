# `cluster-crawl` v2.0.0 Benchmark & Comparison

Measured on Linux (`x86_64`), comparing the standalone **139 KB** pure-Cluster `bin/cluster-crawl` binary (`--llvm -O2`, zero runtime dependencies) against a cold-start **Python 3** `html.parser` script on a **500-page static site** (`500` HTML pages, `2,500` links with cross-page `#anchors`, `500` images, CSS, `sitemap.xml`), plus `lychee` (Rust), `linkinator` (Node.js), and `htmltest` (Go).

---

## 1. Speed & Wake-up Benchmark (5 runs each, including Combined Total)

| Task | Workload | `cluster-crawl` v2.0.0 (min / avg) | Python 3 cold process (min / avg) | Speedup |
| --- | --- | --- | --- | --- |
| **Wake-up / Cold-Start Overhead** | `--version` vs `pass` | **0.37 ms / 0.50 ms** | 7.57 ms / 8.28 ms | **16.6× faster wake-up** |
| **Audit 500-page site (text)** | 500 HTML + cross-page anchors + SEO graph + sitemap | **13.33 ms / 13.70 ms** | 67.61 ms / 69.36 ms | **5.06× faster** |
| **Audit 500-page site (JSON)** | 500 HTML + JSON report | **12.43 ms / 13.54 ms** | 66.55 ms / 68.01 ms | **5.02× faster** |
| **OVERALL COMBINED TOTAL (all 3)** | **All tasks end-to-end** | **26.13 ms / 27.74 ms** | **141.74 ms / 145.65 ms** | **5.25× faster overall** |

---

## 2. Direct Feature & Footprint Comparison

| Feature / Metric | `cluster-crawl` v2.0.0 (Cluster) | `lychee` (Rust) | `linkinator` (Node.js) | `htmltest` (Go) |
| --- | --- | --- | --- | --- |
| **Binary / Runtime Size** | **139 KB** (`cluster-crawl`) / **372 KB** (`cluster-crawl.exe`) | ~5–10 MB | 80+ MB (`node` + `npm`) | ~8–12 MB |
| **External Dependencies** | **0** (for local audits; `curl` optional for `--check-external`) | OpenSSL/rustls | Node.js + npm | None |
| **Broken Internal Links & Clean URLs** | **Yes** (`/about` → `about/index.html`) | Yes | Yes | Yes |
| **Same-Page & Cross-Page `#anchor`** | **Yes (`/page/#id`)** | Yes | Limited | Yes |
| **`srcset`, `<video>`/`<audio>`, `og:image`, CSS `url(...)`** | **Yes** | Partial | Yes | Partial |
| **`sitemap.xml` & `robots.txt` Audit** | **Yes** | No | No | No |
| **Orphan Pages & Duplicate `<title>`/`description`** | **Yes** | No | No | No |
| **JSON-LD & `noindex` Check** | **Yes** | No | No | No |
| **Missing `alt` & Oversized Image Check** | **Yes (`--max-img-kb`)** | No | No | Alt only |
| **`--ignore` & `.crawlignore`** | **Yes** | Yes | Yes | Yes |
| **Live External HTTP/HTTPS Check** | **Yes (`--check-external`)** | **Yes (concurrent)** | **Yes (concurrent)** | Yes |
| **Output Formats** | **Text, `--json`, `--html` dashboard** | Text, JSON, Markdown | Text, JSON | Text |
