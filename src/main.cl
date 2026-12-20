// cluster-crawl v1.0.0 - Pure-Cluster Static Site, Broken Link, Image & SEO Auditor

import std.fs
import std.strbuf
import std.sysutil
import src.scanner
import src.html_audit
import src.site_graph
import src.report

struct CrawlOptions:
    target_path: string
    max_img_kb: int
    strict: int
    json_out: int
    html_out: string
    out_path: string
    show_ext: int
    check_ext: int
    no_orphans: int
    ignores: vector[string]
    quiet: int
    show_help: int
    show_version: int
    err: string

fn default_crawl_options() -> CrawlOptions:
    return CrawlOptions(
        target_path: "", max_img_kb: 250, strict: 0, json_out: 0,
        html_out: "", out_path: "", show_ext: 0, check_ext: 0, no_orphans: 0,
        ignores: vector[string](), quiet: 0,
        show_help: 0, show_version: 0, err: ""
    )

fn print_usage():
    println("cluster-crawl v2.0.0 - Pure-Cluster Broken Link, CSS/Image, Sitemap & SEO Auditor")
    println("")
    println("Usage:")
    println("  cluster-crawl <dist_dir_or_html> [options]")
    println("  cluster-crawl                     (interactive wizard)")
    println("")
    println("Options:")
    println("  --max-img-kb <N>     Warn on images/CSS assets > N KB (default: 250, 0 disables)")
    println("  --ignore <pattern>   Ignore URLs/paths containing pattern (repeatable, or .crawlignore)")
    println("  --no-orphans         Disable orphan page detection")
    println("  --strict             Exit with code 1 on warnings as well as errors")
    println("  --external           Include deduplicated external URL inventory")
    println("  --check-external     Verify external HTTP/HTTPS URLs live (2xx/3xx)")
    println("  --json               Emit structured JSON audit report")
    println("  --html <out.html>    Write standalone HTML audit dashboard")
    println("  -o, --out <path>     Write text/JSON report to file instead of stdout")
    println("  --quiet              Only emit report if issues are found")
    println("  --help, --version    Show help or version")

fn parse_int_simple(s: string) -> int:
    mut v := 0
    p := str_cstr(s)
    mut i := 0
    while i < len(s):
        c := ptr_read_u8(ptr_add(p, i)) & 255
        if c >= 48 and c <= 57:
            v = v * 10 + (c - 48)
        i += 1
    return v

fn crawl_read_line() -> string:
    one := mem_alloc(2)
    mut out := ""
    mut done := 0
    while done == 0:
        n := sys_posix_read(0, one, 1)
        if n <= 0:
            done = 1
        else:
            b := ptr_read_u8(one) & 255
            if b == 10:
                done = 1
            elif b != 13:
                out = out + chr(b)
    mem_free(one)
    return out

fn run_interactive_wizard() -> CrawlOptions:
    mut opt := default_crawl_options()
    println("=== cluster-crawl Interactive Wizard ===")
    print("Site folder (e.g. dist or examples/sample_site): ")
    opt.target_path = cc_trim(crawl_read_line())
    if opt.target_path == "":
        opt.err = "no target directory provided"
        return opt
    print("Max image size KB before warning (default 250): ")
    mk := cc_trim(crawl_read_line())
    if mk != "":
        opt.max_img_kb = parse_int_simple(mk)
    print("Output format [text / json] (default text): ")
    fm := cc_trim(crawl_read_line())
    if fm == "json":
        opt.json_out = 1
    return opt

fn parse_cli_options() -> CrawlOptions:
    mut opt := default_crawl_options()
    argc := sys_argc()
    mut pos := vector[string]()
    mut i := 0
    while i < argc:
        a := sys_arg(i)
        if a == "--help" or a == "-h":
            opt.show_help = 1
            return opt
        elif a == "--version" or a == "-v":
            opt.show_version = 1
            return opt
        elif a == "--max-img-kb":
            i += 1
            if i >= argc:
                opt.err = "missing value for --max-img-kb"
                return opt
            opt.max_img_kb = parse_int_simple(sys_arg(i))
        elif a == "--ignore":
            i += 1
            if i >= argc:
                opt.err = "missing value for --ignore"
                return opt
            opt.ignores.push(sys_arg(i))
        elif a == "--no-orphans":
            opt.no_orphans = 1
        elif a == "--strict":
            opt.strict = 1
        elif a == "--external":
            opt.show_ext = 1
        elif a == "--check-external":
            opt.show_ext = 1
            opt.check_ext = 1
        elif a == "--json":
            opt.json_out = 1
        elif a == "--html":
            i += 1
            if i >= argc:
                opt.err = "missing value for --html"
                return opt
            opt.html_out = sys_arg(i)
        elif a == "-o" or a == "--out":
            i += 1
            if i >= argc:
                opt.err = "missing value for --out"
                return opt
            opt.out_path = sys_arg(i)
        elif a == "--quiet":
            opt.quiet = 1
        else:
            pos.push(a)
        i += 1

    if pos.len() == 0:
        opt.err = "no target directory or HTML file specified"
        return opt
    opt.target_path = cc_strip_trailing_slash(pos[0])
    return opt

fn load_crawlignore(root_dir: string, &ignores: vector[string]):
    ig_path := cc_join_path(root_dir, ".crawlignore")
    if path_exists(ig_path) == 0: return
    text := read_text(ig_path)
    p := str_cstr(text)
    n := len(text)
    mut pos := 0
    while pos < n:
        ls := pos
        while pos < n and (ptr_read_u8(ptr_add(p, pos)) & 255) != 10:
            pos += 1
        ll := pos - ls
        if pos < n and (ptr_read_u8(ptr_add(p, pos)) & 255) == 10: pos += 1
        mut sb := strbuf_new(ll + 1)
        if ll > 0: strbuf_push_bytes(&sb, ptr_add(p, ls), ll)
        ln := cc_trim(strbuf_finish(&sb))
        strbuf_free(&sb)
        if ln != "" and cc_starts_with(ln, "#") == 0:
            ignores.push(ln)

fn check_external_urls(&rep: AuditReport):
    mut i := 0
    while i < rep.external_links.len():
        url := rep.external_links[i]
        if cc_starts_with(cc_lower(url), "http://") != 0 or cc_starts_with(cc_lower(url), "https://") != 0:
            fmt_arg := chr(37) + chr(123) + "http_code" + chr(125)
            cmd := "curl -sIL --max-time 5 -o /dev/null -w \"" + fmt_arg + "\" \"" + url + "\""
            code_s := cc_trim(sys_exec_capture(cmd))
            code := parse_int_simple(code_s)
            if code == 0 or code >= 400:
                add_issue(&rep, "ERROR", "broken-external", rep.root_dir, 1, "external URL returned HTTP " + str(code) + ": " + url)
        i += 1

fn main() -> int:
    mut opt := default_crawl_options()
    if sys_argc() == 0:
        opt = run_interactive_wizard()
    else:
        opt = parse_cli_options()

    if opt.show_help != 0:
        print_usage()
        return 0
    if opt.show_version != 0:
        println("cluster-crawl 2.0.0 (pure Cluster)")
        return 0
    if opt.err != "":
        println("Error: " + opt.err)
        return 1

    if path_exists(opt.target_path) == 0:
        println("Error: path not found: " + opt.target_path)
        return 1

    mut html_files := vector[string]()
    mut css_files := vector[string]()
    mut all_files := vector[string]()
    mut root_dir := opt.target_path
    if dir_exists(opt.target_path) != 0:
        cc_collect_files(opt.target_path, &html_files, &css_files, &all_files)
    else:
        root_dir = cc_dirname(opt.target_path)
        if root_dir == "": root_dir = "."
        html_files.push(opt.target_path)
        all_files.push(opt.target_path)

    load_crawlignore(root_dir, &opt.ignores)

    mut rep := AuditReport(
        root_dir: root_dir, pages_scanned: html_files.len(),
        links_checked: 0, images_checked: 0, sitemap_urls: 0,
        errors: 0, warnings: 0, issues: vector[AuditIssue](), external_links: vector[string]()
    )

    mut pages := vector[PageMeta]()
    mut anchors := vector[CrossAnchorRef]()
    mut inc_targets := vector[string]()
    mut inc_sources := vector[string]()

    mut i := 0
    while i < html_files.len():
        if cc_is_ignored(html_files[i], opt.ignores) == 0:
            audit_html_file(&rep, html_files[i], opt.max_img_kb, opt.show_ext, opt.ignores, &pages, &anchors, &inc_targets, &inc_sources)
        i += 1

    i = 0
    while i < css_files.len():
        if cc_is_ignored(css_files[i], opt.ignores) == 0:
            audit_css_file(&rep, css_files[i], opt.max_img_kb, opt.ignores)
        i += 1

    if opt.no_orphans == 0:
        check_site_graph(&rep, &pages, anchors, inc_targets, inc_sources)

    sm := cc_join_path(root_dir, "sitemap.xml")
    if path_exists(sm) != 0:
        audit_sitemap_xml(&rep, sm)

    rb := cc_join_path(root_dir, "robots.txt")
    if path_exists(rb) != 0:
        audit_robots_txt(&rep, rb)

    if opt.check_ext != 0:
        check_external_urls(&rep)

    if opt.html_out != "":
        ok_h := write_text(opt.html_out, format_report_html(rep))
        if ok_h == 0:
            println("Error: failed to write " + opt.html_out)
            return 1

    out_str := if opt.json_out != 0: format_report_json(rep) else: format_report_text(rep, opt.show_ext)
    if opt.out_path != "":
        ok_o := write_text(opt.out_path, out_str)
        if ok_o == 0:
            println("Error: failed to write " + opt.out_path)
            return 1
    elif opt.quiet == 0 or rep.errors > 0 or (opt.strict != 0 and rep.warnings > 0):
        print(out_str)

    if rep.errors > 0:
        return 1
    if opt.strict != 0 and rep.warnings > 0:
        return 1
    return 0
