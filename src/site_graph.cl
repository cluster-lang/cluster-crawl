// Site-wide SEO graph, cross-page #anchor verification, CSS url(...) audit, and robots.txt audit
import std.fs
import std.strbuf

struct PageMeta:
    path: string
    title: string
    description: string
    ids: vector[string]
    incoming_links: int

struct CrossAnchorRef:
    src_file: string
    src_line: int
    target_file: string
    fragment: string

fn sg_find_page(pages: vector[PageMeta], target_path: string) -> int:
    mut i := 0
    while i < pages.len():
        if pages[i].path == target_path:
            return i
        i += 1
    return -1

fn sg_mark_incoming(&pages: vector[PageMeta], target_path: string, from_path: string):
    if target_path == from_path: return
    idx := sg_find_page(pages, target_path)
    if idx >= 0:
        pages[idx].incoming_links = pages[idx].incoming_links + 1

fn sg_has_id(ids: vector[string], frag: string) -> int:
    mut i := 0
    while i < ids.len():
        if ids[i] == frag:
            return 1
        i += 1
    return 0

fn check_site_graph(&rep: AuditReport, &pages: vector[PageMeta], anchors: vector[CrossAnchorRef], incoming_targets: vector[string], incoming_sources: vector[string]):
    // 1. Mark incoming link counts
    mut li := 0
    while li < incoming_targets.len():
        sg_mark_incoming(&pages, incoming_targets[li], incoming_sources[li])
        li += 1

    // 2. Cross-page #anchor verification
    mut ai := 0
    while ai < anchors.len():
        a := anchors[ai]
        pidx := sg_find_page(pages, a.target_file)
        if pidx >= 0:
            if sg_has_id(pages[pidx].ids, a.fragment) == 0:
                add_issue(&rep, "ERROR", "broken-anchor", a.src_file, a.src_line, "broken cross-page anchor: #" + a.fragment + " in " + a.target_file)
        ai += 1

    // 3. Duplicate <title> and <meta description> across pages
    mut i := 0
    while i < pages.len():
        pi := pages[i]
        if pi.title != "":
            mut j := i + 1
            while j < pages.len():
                if pages[j].title == pi.title:
                    add_issue(&rep, "WARN", "seo", pages[j].path, 1, "duplicate <title> also used in " + pi.path)
                    break
                j += 1
        if pi.description != "":
            mut j := i + 1
            while j < pages.len():
                if pages[j].description == pi.description:
                    add_issue(&rep, "WARN", "seo", pages[j].path, 1, "duplicate meta description also used in " + pi.path)
                    break
                j += 1
        i += 1

    // 4. Orphan page detection (pages with 0 incoming links when site has > 1 page)
    if pages.len() > 1:
        i = 0
        while i < pages.len():
            pg := pages[i]
            is_entry := if cc_ends_with_ci(pg.path, "/index.html") != 0 or pg.path == "index.html" or cc_ends_with_ci(pg.path, "/404.html") != 0 or pg.path == "404.html": 1 else: 0
            if is_entry == 0 and pg.incoming_links == 0:
                add_issue(&rep, "WARN", "orphan-page", pg.path, 1, "orphan page: no incoming internal links found")
            i += 1

fn audit_css_file(&rep: AuditReport, css_path: string, max_img_kb: int, ignores: vector[string]):
    text := read_text(css_path)
    p := str_cstr(text)
    n := len(text)
    mut pos := 0
    mut line := 1
    while pos < n:
        ch := ptr_read_u8(ptr_add(p, pos)) & 255
        if ch == 10: line += 1
        // Match url( case-insensitively
        if (ch == 117 or ch == 85) and pos + 4 < n:
            c1 := ptr_read_u8(ptr_add(p, pos + 1)) & 255
            c2 := ptr_read_u8(ptr_add(p, pos + 2)) & 255
            c3 := ptr_read_u8(ptr_add(p, pos + 3)) & 255
            if (c1 == 114 or c1 == 82) and (c2 == 108 or c2 == 76) and c3 == 40:
                url_line := line
                pos += 4
                mut usb := strbuf_new(64)
                while pos < n and (ptr_read_u8(ptr_add(p, pos)) & 255) != 41:
                    uc := ptr_read_u8(ptr_add(p, pos)) & 255
                    if uc == 10: line += 1
                    strbuf_push_char(&usb, uc)
                    pos += 1
                raw_u := cc_trim(strbuf_finish(&usb))
                strbuf_free(&usb)
                // Strip optional quotes '...' or "..."
                mut clean_u := raw_u
                rn := len(raw_u)
                if rn >= 2:
                    rp := str_cstr(raw_u)
                    q0 := ptr_read_u8(rp) & 255
                    q1 := ptr_read_u8(ptr_add(rp, rn - 1)) & 255
                    if (q0 == 34 and q1 == 34) or (q0 == 39 and q1 == 39):
                        mut csb := strbuf_new(rn)
                        strbuf_push_bytes(&csb, ptr_add(rp, 1), rn - 2)
                        clean_u = cc_trim(strbuf_finish(&csb))
                        strbuf_free(&csb)
                if clean_u != "" and cc_is_ignored(clean_u, ignores) == 0:
                    rep.links_checked += 1
                    r := resolve_local_url(rep.root_dir, css_path, clean_u)
                    if r.is_external == 0 and r.is_ignored == 0:
                        if r.ok == 0:
                            add_issue(&rep, "ERROR", "broken-link", css_path, url_line, "broken CSS url(): " + clean_u)
                        elif max_img_kb > 0:
                            sz := cc_file_size(r.resolved_path)
                            if sz > max_img_kb * 1024:
                                add_issue(&rep, "WARN", "oversized-image", css_path, url_line, "oversized CSS asset (" + str(sz / 1024) + " KB): " + clean_u)
                continue
        pos += 1

fn audit_robots_txt(&rep: AuditReport, robots_path: string):
    if path_exists(robots_path) == 0: return
    text := read_text(robots_path)
    p := str_cstr(text)
    n := len(text)
    mut pos := 0
    mut line := 1
    mut in_star := 0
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
        low := cc_lower(ln)
        if cc_starts_with(low, "user-agent:") != 0:
            in_star = if cc_str_contains(low, "*") != 0: 1 else: 0
        elif in_star != 0 and low == "disallow: /":
            add_issue(&rep, "WARN", "seo", robots_path, line, "robots.txt blocks entire site (Disallow: / for User-agent: *)")
        elif cc_starts_with(low, "sitemap:") != 0:
            // Extract URL after Sitemap:
            mut sm_u := ""
            if len(ln) > 8:
                mut ssb := strbuf_new(len(ln))
                strbuf_push_bytes(&ssb, ptr_add(str_cstr(ln), 8), len(ln) - 8)
                sm_u = cc_trim(strbuf_finish(&ssb))
                strbuf_free(&ssb)
            if sm_u != "":
                mut rel := sm_u
                lp := str_cstr(sm_u)
                mut k := 0
                mut slashes := 0
                while k < len(sm_u):
                    if (ptr_read_u8(ptr_add(lp, k)) & 255) == 47:
                        slashes += 1
                        if slashes == 3:
                            mut rsb := strbuf_new(len(sm_u) - k + 1)
                            strbuf_push_bytes(&rsb, ptr_add(lp, k), len(sm_u) - k)
                            rel = strbuf_finish(&rsb)
                            strbuf_free(&rsb)
                            break
                    k += 1
                r := resolve_local_url(rep.root_dir, robots_path, rel)
                if r.is_external == 0 and r.ok == 0:
                    add_issue(&rep, "ERROR", "sitemap", robots_path, line, "robots.txt Sitemap target not found: " + sm_u)
        line += 1
