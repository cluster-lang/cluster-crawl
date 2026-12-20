// Single-pass HTML link, anchor, image, and SEO auditor + sitemap.xml verifier
import std.fs
import std.strbuf

struct AuditIssue:
    severity: string   // ERROR or WARN
    category: string   // broken-link, missing-alt, oversized-image, seo, sitemap
    file: string
    line: int
    message: string

struct AuditReport:
    root_dir: string
    pages_scanned: int
    links_checked: int
    images_checked: int
    sitemap_urls: int
    errors: int
    warnings: int
    issues: vector[AuditIssue]
    external_links: vector[string]

struct HtmlAttr:
    name: string
    val: string
    has_val: int

fn add_issue(&rep: AuditReport, sev: string, cat: string, file: string, line: int, msg: string):
    if sev == "ERROR":
        rep.errors += 1
    else:
        rep.warnings += 1
    rep.issues.push(AuditIssue(severity: sev, category: cat, file: file, line: line, message: msg))

fn add_external(&rep: AuditReport, url: string):
    mut i := 0
    while i < rep.external_links.len():
        if rep.external_links[i] == url:
            return
        i += 1
    rep.external_links.push(url)

fn normalize_rel_path(raw: string, keep_lead: int) -> string:
    mut segs := vector[string]()
    p := str_cstr(raw)
    n := len(raw)
    mut start := 0
    mut i := 0
    while i <= n:
        if i == n or (ptr_read_u8(ptr_add(p, i)) & 255) == 47:
            if i > start:
                mut sb := strbuf_new(i - start + 1)
                strbuf_push_bytes(&sb, ptr_add(p, start), i - start)
                seg := strbuf_finish(&sb)
                strbuf_free(&sb)
                if seg == "..":
                    if segs.len() > 0:
                        // Pop last segment
                        mut ns := vector[string]()
                        mut k := 0
                        while k < segs.len() - 1:
                            ns.push(segs[k])
                            k += 1
                        segs = ns
                elif seg != ".":
                    segs.push(seg)
            start = i + 1
        i += 1

    mut out := strbuf_new(n + 2)
    if keep_lead != 0 and n > 0 and (ptr_read_u8(p) & 255) == 47:
        strbuf_push_char(&out, 47)
    mut k := 0
    while k < segs.len():
        if k > 0: strbuf_push_char(&out, 47)
        strbuf_push(&out, segs[k])
        k += 1
    res := strbuf_finish(&out)
    strbuf_free(&out)
    return res

fn split_url_parts(url: string, &path_out: string, &frag_out: string):
    // Strip ?query and #fragment
    p := str_cstr(url)
    n := len(url)
    mut end_path := n
    mut hash_pos := -1
    mut i := 0
    while i < n:
        c := ptr_read_u8(ptr_add(p, i)) & 255
        if c == 35 and hash_pos < 0:
            hash_pos = i
            if i < end_path: end_path = i
        elif c == 63 and hash_pos < 0:
            if i < end_path: end_path = i
        i += 1

    mut psb := strbuf_new(end_path + 1)
    if end_path > 0: strbuf_push_bytes(&psb, p, end_path)
    path_out = strbuf_finish(&psb)
    strbuf_free(&psb)

    if hash_pos >= 0 and hash_pos + 1 < n:
        mut fsb := strbuf_new(n - hash_pos)
        strbuf_push_bytes(&fsb, ptr_add(p, hash_pos + 1), n - hash_pos - 1)
        frag_out = strbuf_finish(&fsb)
        strbuf_free(&fsb)
    else:
        frag_out = ""

struct UrlResolve:
    ok: int
    resolved_path: string
    is_external: int
    is_ignored: int
    fragment: string

fn resolve_local_url(root_dir: string, page_path: string, raw_url: string) -> UrlResolve:
    u := cc_trim(raw_url)
    if u == "" or cc_starts_with(u, "mailto:") != 0 or cc_starts_with(u, "tel:") != 0 or cc_starts_with(u, "javascript:") != 0 or cc_starts_with(u, "data:") != 0:
        return UrlResolve(ok: 1, resolved_path: "", is_external: 0, is_ignored: 1, fragment: "")

    lu := cc_lower(u)
    if cc_starts_with(lu, "http://") != 0 or cc_starts_with(lu, "https://") != 0 or cc_starts_with(lu, "//") != 0:
        return UrlResolve(ok: 1, resolved_path: "", is_external: 1, is_ignored: 0, fragment: "")

    mut url_path := ""
    mut frag := ""
    // Split manually without &string
    p := str_cstr(u)
    n := len(u)
    mut end_path := n
    mut hash_pos := -1
    mut i := 0
    while i < n:
        c := ptr_read_u8(ptr_add(p, i)) & 255
        if c == 35 and hash_pos < 0:
            hash_pos = i
            if i < end_path: end_path = i
        elif c == 63 and hash_pos < 0:
            if i < end_path: end_path = i
        i += 1
    mut psb := strbuf_new(end_path + 1)
    if end_path > 0: strbuf_push_bytes(&psb, p, end_path)
    url_path = strbuf_finish(&psb)
    strbuf_free(&psb)
    if hash_pos >= 0 and hash_pos + 1 < n:
        mut fsb := strbuf_new(n - hash_pos)
        strbuf_push_bytes(&fsb, ptr_add(p, hash_pos + 1), n - hash_pos - 1)
        frag = strbuf_finish(&fsb)
        strbuf_free(&fsb)

    if url_path == "":
        // Same-page #anchor
        return UrlResolve(ok: 1, resolved_path: page_path, is_external: 0, is_ignored: 0, fragment: frag)

    mut combined := ""
    if (ptr_read_u8(str_cstr(url_path)) & 255) == 47:
        // Root-relative URL
        norm := normalize_rel_path(url_path, 0)
        combined = cc_join_path(root_dir, norm)
    else:
        base_dir := cc_dirname(page_path)
        norm := normalize_rel_path(cc_join_path(base_dir, url_path), 1)
        combined = norm

    // Check exact file, dir/index.html, or clean-url .html
    if path_exists(combined) != 0 and dir_exists(combined) == 0:
        return UrlResolve(ok: 1, resolved_path: combined, is_external: 0, is_ignored: 0, fragment: frag)
    if dir_exists(combined) != 0:
        idx := cc_join_path(combined, "index.html")
        if path_exists(idx) != 0:
            return UrlResolve(ok: 1, resolved_path: idx, is_external: 0, is_ignored: 0, fragment: frag)
        idx2 := cc_join_path(combined, "index.htm")
        if path_exists(idx2) != 0:
            return UrlResolve(ok: 1, resolved_path: idx2, is_external: 0, is_ignored: 0, fragment: frag)
    if path_exists(combined + ".html") != 0:
        return UrlResolve(ok: 1, resolved_path: combined + ".html", is_external: 0, is_ignored: 0, fragment: frag)

    return UrlResolve(ok: 0, resolved_path: combined, is_external: 0, is_ignored: 0, fragment: frag)

fn attr_find(attrs: vector[HtmlAttr], name: string) -> int:
    mut i := 0
    while i < attrs.len():
        if attrs[i].name == name:
            return i
        i += 1
    return -1

fn has_page_id(ids: vector[string], target: string) -> int:
    mut i := 0
    while i < ids.len():
        if ids[i] == target:
            return 1
        i += 1
    return 0

fn audit_srcset_attr(&rep: AuditReport, page_path: string, tag_line: int, srcset: string, max_img_kb: int, ignores: vector[string]):
    p := str_cstr(srcset)
    n := len(srcset)
    mut start := 0
    mut i := 0
    while i <= n:
        if i == n or (ptr_read_u8(ptr_add(p, i)) & 255) == 44:
            if i > start:
                mut sb := strbuf_new(i - start + 1)
                strbuf_push_bytes(&sb, ptr_add(p, start), i - start)
                part := cc_trim(strbuf_finish(&sb))
                strbuf_free(&sb)
                if part != "":
                    // Take first whitespace-delimited URL token
                    mut usb := strbuf_new(len(part) + 1)
                    pp := str_cstr(part)
                    mut k := 0
                    while k < len(part):
                        c := ptr_read_u8(ptr_add(pp, k)) & 255
                        if c == 32 or c == 9: break
                        strbuf_push_char(&usb, c)
                        k += 1
                    u := strbuf_finish(&usb)
                    strbuf_free(&usb)
                    if u != "" and cc_is_ignored(u, ignores) == 0:
                        rep.links_checked += 1
                        r := resolve_local_url(rep.root_dir, page_path, u)
                        if r.is_external == 0 and r.is_ignored == 0:
                            if r.ok == 0:
                                add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken srcset URL: " + u)
                            elif max_img_kb > 0:
                                sz := cc_file_size(r.resolved_path)
                                if sz > max_img_kb * 1024:
                                    add_issue(&rep, "WARN", "oversized-image", page_path, tag_line, "oversized srcset image (" + str(sz / 1024) + " KB): " + u)
            start = i + 1
        i += 1

fn audit_html_file(&rep: AuditReport, page_path: string, max_img_kb: int, check_ext: int, ignores: vector[string], &pages: vector[PageMeta], &anchors: vector[CrossAnchorRef], &inc_targets: vector[string], &inc_sources: vector[string]):
    text := read_text(page_path)
    p := str_cstr(text)
    n := len(text)
    mut pos := 0
    mut line := 1

    mut has_html_lang := 0
    mut has_title := 0
    mut title_text := ""
    mut title_line := 1
    mut in_title := 0
    mut has_desc := 0
    mut desc_text := ""
    mut has_viewport := 0
    mut has_canonical := 0
    mut has_og_title := 0
    mut has_og_desc := 0
    mut has_og_img := 0
    mut h1_count := 0
    mut h1_line := 1

    mut page_ids := vector[string]()
    mut same_page_frags := vector[string]()
    mut same_page_frag_lines := vector[int]()

    while pos < n:
        c := ptr_read_u8(ptr_add(p, pos)) & 255
        if c == 10:
            line += 1
            pos += 1
            continue
        if c != 60:
            if in_title != 0:
                mut tsb := strbuf_new(32)
                while pos < n and (ptr_read_u8(ptr_add(p, pos)) & 255) != 60:
                    ch := ptr_read_u8(ptr_add(p, pos)) & 255
                    if ch == 10: line += 1
                    strbuf_push_char(&tsb, ch)
                    pos += 1
                title_text = title_text + strbuf_finish(&tsb)
                strbuf_free(&tsb)
                continue
            pos += 1
            continue

        // HTML comment <!-- ... -->
        if pos + 3 < n and (ptr_read_u8(ptr_add(p, pos + 1)) & 255) == 33 and (ptr_read_u8(ptr_add(p, pos + 2)) & 255) == 45 and (ptr_read_u8(ptr_add(p, pos + 3)) & 255) == 45:
            pos += 4
            while pos + 2 < n:
                ch := ptr_read_u8(ptr_add(p, pos)) & 255
                if ch == 10: line += 1
                if ch == 45 and (ptr_read_u8(ptr_add(p, pos + 1)) & 255) == 45 and (ptr_read_u8(ptr_add(p, pos + 2)) & 255) == 62:
                    pos += 3
                    break
                pos += 1
            continue

        tag_line := line
        pos += 1
        if pos >= n: break
        // Closing tag?
        mut is_close := 0
        if (ptr_read_u8(ptr_add(p, pos)) & 255) == 47:
            is_close = 1
            pos += 1

        // Read tag name
        mut nsb := strbuf_new(16)
        while pos < n:
            ch := ptr_read_u8(ptr_add(p, pos)) & 255
            if ch == 32 or ch == 9 or ch == 10 or ch == 13 or ch == 62 or ch == 47:
                break
            strbuf_push_char(&nsb, ch)
            pos += 1
        tag := cc_lower(strbuf_finish(&nsb))
        strbuf_free(&nsb)

        // Parse attributes until '>'
        mut attrs := vector[HtmlAttr]()
        while pos < n:
            ch := ptr_read_u8(ptr_add(p, pos)) & 255
            if ch == 10:
                line += 1
                pos += 1
                continue
            if ch == 32 or ch == 9 or ch == 13 or ch == 47:
                pos += 1
                continue
            if ch == 62:
                pos += 1
                break

            mut an_sb := strbuf_new(16)
            while pos < n:
                ac := ptr_read_u8(ptr_add(p, pos)) & 255
                if ac == 61 or ac == 32 or ac == 9 or ac == 10 or ac == 13 or ac == 62 or ac == 47:
                    break
                strbuf_push_char(&an_sb, ac)
                pos += 1
            aname := cc_lower(strbuf_finish(&an_sb))
            strbuf_free(&an_sb)

            while pos < n and ((ptr_read_u8(ptr_add(p, pos)) & 255) == 32 or (ptr_read_u8(ptr_add(p, pos)) & 255) == 9):
                pos += 1

            mut aval := ""
            mut has_v := 0
            if pos < n and (ptr_read_u8(ptr_add(p, pos)) & 255) == 61:
                has_v = 1
                pos += 1
                while pos < n and ((ptr_read_u8(ptr_add(p, pos)) & 255) == 32 or (ptr_read_u8(ptr_add(p, pos)) & 255) == 9):
                    pos += 1
                if pos < n:
                    qc := ptr_read_u8(ptr_add(p, pos)) & 255
                    mut av_sb := strbuf_new(64)
                    if qc == 34 or qc == 39:
                        pos += 1
                        while pos < n:
                            vc := ptr_read_u8(ptr_add(p, pos)) & 255
                            if vc == 10: line += 1
                            pos += 1
                            if vc == qc: break
                            strbuf_push_char(&av_sb, vc)
                    else:
                        while pos < n:
                            vc := ptr_read_u8(ptr_add(p, pos)) & 255
                            if vc == 32 or vc == 9 or vc == 10 or vc == 13 or vc == 62:
                                break
                            strbuf_push_char(&av_sb, vc)
                            pos += 1
                    aval = strbuf_finish(&av_sb)
                    strbuf_free(&av_sb)
            if aname != "":
                attrs.push(HtmlAttr(name: aname, val: aval, has_val: has_v))

        if is_close != 0:
            if tag == "title":
                in_title = 0
            continue

        // Skip <script> or <style> raw body (also validate JSON-LD)
        if tag == "script" or tag == "style":
            mut is_jsonld := 0
            if tag == "script":
                ti := attr_find(attrs, "type")
                if ti >= 0 and cc_lower(cc_trim(attrs[ti].val)) == "application/ld+json":
                    is_jsonld = 1
                si := attr_find(attrs, "src")
                if si >= 0 and cc_is_ignored(attrs[si].val, ignores) == 0:
                    rep.links_checked += 1
                    r := resolve_local_url(rep.root_dir, page_path, attrs[si].val)
                    if r.is_external != 0:
                        if check_ext != 0: add_external(&rep, attrs[si].val)
                    elif r.is_ignored == 0 and r.ok == 0:
                        add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken script src: " + attrs[si].val)
            close_pat := "</" + tag
            mut body_sb := strbuf_new(64)
            while pos < n:
                ch := ptr_read_u8(ptr_add(p, pos)) & 255
                if ch == 10: line += 1
                if ch == 60 and pos + len(close_pat) < n:
                    mut m := 1
                    mut k := 0
                    while k < len(close_pat):
                        bc := ptr_read_u8(ptr_add(p, pos + k)) & 255
                        lc := if bc >= 65 and bc <= 90: (bc + 32) else: bc
                        if lc != (ptr_read_u8(ptr_add(str_cstr(close_pat), k)) & 255):
                            m = 0
                            break
                        k += 1
                    if m != 0:
                        pos += len(close_pat)
                        while pos < n and (ptr_read_u8(ptr_add(p, pos)) & 255) != 62:
                            pos += 1
                        if pos < n: pos += 1
                        break
                if is_jsonld != 0:
                    strbuf_push_char(&body_sb, ch)
                pos += 1
            if is_jsonld != 0:
                jbody := cc_trim(strbuf_finish(&body_sb))
                if jbody == "":
                    add_issue(&rep, "WARN", "seo", page_path, tag_line, "empty <script type=\"application/ld+json\">")
                else:
                    jc := ptr_read_u8(str_cstr(jbody)) & 255
                    if jc != 123 and jc != 91:
                        add_issue(&rep, "ERROR", "seo", page_path, tag_line, "invalid JSON-LD payload (must start with '{' or '[')")
            strbuf_free(&body_sb)
            continue

        // Record id="..."
        id_i := attr_find(attrs, "id")
        if id_i >= 0 and attrs[id_i].val != "":
            page_ids.push(attrs[id_i].val)

        if tag == "html":
            li := attr_find(attrs, "lang")
            if li >= 0 and cc_trim(attrs[li].val) != "":
                has_html_lang = 1
        elif tag == "title":
            has_title = 1
            title_line = tag_line
            in_title = 1
        elif tag == "h1":
            h1_count += 1
            if h1_count == 1: h1_line = tag_line
        elif tag == "meta":
            ni := attr_find(attrs, "name")
            pi := attr_find(attrs, "property")
            ci := attr_find(attrs, "content")
            cval := if ci >= 0: cc_trim(attrs[ci].val) else: ""
            if ni >= 0:
                mn := cc_lower(attrs[ni].val)
                if mn == "description" and cval != "":
                    has_desc = 1
                    desc_text = cval
                elif mn == "viewport" and cval != "": has_viewport = 1
                elif mn == "robots" and cc_str_contains(cc_lower(cval), "noindex") != 0:
                    add_issue(&rep, "WARN", "seo", page_path, tag_line, "page has <meta name=\"robots\" content=\"...noindex...\">")
            if pi >= 0:
                mp := cc_lower(attrs[pi].val)
                if mp == "og:title" and cval != "": has_og_title = 1
                elif mp == "og:description" and cval != "": has_og_desc = 1
                elif mp == "og:image" and cval != "":
                    has_og_img = 1
                    if cc_is_ignored(cval, ignores) == 0:
                        r_og := resolve_local_url(rep.root_dir, page_path, cval)
                        if r_og.is_external == 0 and r_og.is_ignored == 0 and r_og.ok == 0:
                            add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken og:image local path: " + cval)
        elif tag == "link":
            ri := attr_find(attrs, "rel")
            hi := attr_find(attrs, "href")
            if ri >= 0 and cc_lower(attrs[ri].val) == "canonical" and hi >= 0 and cc_trim(attrs[hi].val) != "":
                has_canonical = 1
            if hi >= 0 and cc_is_ignored(attrs[hi].val, ignores) == 0:
                rep.links_checked += 1
                r := resolve_local_url(rep.root_dir, page_path, attrs[hi].val)
                if r.is_external != 0:
                    if check_ext != 0: add_external(&rep, attrs[hi].val)
                elif r.is_ignored == 0 and r.ok == 0:
                    add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken <link> href: " + attrs[hi].val)
        elif tag == "a":
            hi := attr_find(attrs, "href")
            if hi >= 0 and cc_is_ignored(attrs[hi].val, ignores) == 0:
                rep.links_checked += 1
                r := resolve_local_url(rep.root_dir, page_path, attrs[hi].val)
                if r.is_external != 0:
                    if check_ext != 0: add_external(&rep, attrs[hi].val)
                elif r.is_ignored == 0:
                    if r.ok == 0:
                        add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken link href: " + attrs[hi].val)
                    else:
                        inc_targets.push(r.resolved_path)
                        inc_sources.push(page_path)
                        if r.fragment != "":
                            if r.resolved_path == page_path:
                                same_page_frags.push(r.fragment)
                                same_page_frag_lines.push(tag_line)
                            else:
                                anchors.push(CrossAnchorRef(src_file: page_path, src_line: tag_line, target_file: r.resolved_path, fragment: r.fragment))
        elif tag == "img":
            rep.images_checked += 1
            si := attr_find(attrs, "src")
            ai := attr_find(attrs, "alt")
            ssi := attr_find(attrs, "srcset")
            if ai < 0:
                add_issue(&rep, "WARN", "missing-alt", page_path, tag_line, "<img> missing alt attribute")
            elif cc_trim(attrs[ai].val) == "":
                add_issue(&rep, "WARN", "missing-alt", page_path, tag_line, "<img> has empty alt attribute")
            if si >= 0 and cc_is_ignored(attrs[si].val, ignores) == 0:
                r := resolve_local_url(rep.root_dir, page_path, attrs[si].val)
                if r.is_external != 0:
                    if check_ext != 0: add_external(&rep, attrs[si].val)
                elif r.is_ignored == 0:
                    if r.ok == 0:
                        add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken image src: " + attrs[si].val)
                    else:
                        sz := cc_file_size(r.resolved_path)
                        if max_img_kb > 0 and sz > max_img_kb * 1024:
                            kb := sz / 1024
                            add_issue(&rep, "WARN", "oversized-image", page_path, tag_line, "oversized image (" + str(kb) + " KB > " + str(max_img_kb) + " KB): " + attrs[si].val)
            if ssi >= 0:
                audit_srcset_attr(&rep, page_path, tag_line, attrs[ssi].val, max_img_kb, ignores)
        elif tag == "source" or tag == "video" or tag == "audio":
            si := attr_find(attrs, "src")
            ssi := attr_find(attrs, "srcset")
            pi := attr_find(attrs, "poster")
            if si >= 0 and cc_is_ignored(attrs[si].val, ignores) == 0:
                rep.links_checked += 1
                r := resolve_local_url(rep.root_dir, page_path, attrs[si].val)
                if r.is_external == 0 and r.is_ignored == 0 and r.ok == 0:
                    add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken <" + tag + "> src: " + attrs[si].val)
            if pi >= 0 and cc_is_ignored(attrs[pi].val, ignores) == 0:
                rep.links_checked += 1
                r := resolve_local_url(rep.root_dir, page_path, attrs[pi].val)
                if r.is_external == 0 and r.is_ignored == 0 and r.ok == 0:
                    add_issue(&rep, "ERROR", "broken-link", page_path, tag_line, "broken <video> poster: " + attrs[pi].val)
            if ssi >= 0:
                audit_srcset_attr(&rep, page_path, tag_line, attrs[ssi].val, max_img_kb, ignores)

    // Verify same-page #fragments
    mut fi := 0
    while fi < same_page_frags.len():
        if has_page_id(page_ids, same_page_frags[fi]) == 0:
            add_issue(&rep, "ERROR", "broken-anchor", page_path, same_page_frag_lines[fi], "broken same-page anchor: #" + same_page_frags[fi])
        fi += 1

    // Page-level SEO checks
    if has_html_lang == 0:
        add_issue(&rep, "WARN", "seo", page_path, 1, "<html> missing lang attribute")
    if has_title == 0 or cc_trim(title_text) == "":
        add_issue(&rep, "WARN", "seo", page_path, title_line, "missing or empty <title>")
    elif len(cc_trim(title_text)) > 65:
        add_issue(&rep, "WARN", "seo", page_path, title_line, "<title> exceeds 65 chars (" + str(len(cc_trim(title_text))) + " chars)")
    if has_desc == 0:
        add_issue(&rep, "WARN", "seo", page_path, 1, "missing <meta name=\"description\">")
    if has_viewport == 0:
        add_issue(&rep, "WARN", "seo", page_path, 1, "missing <meta name=\"viewport\">")
    if has_canonical == 0:
        add_issue(&rep, "WARN", "seo", page_path, 1, "missing <link rel=\"canonical\">")
    if has_og_title == 0 or has_og_desc == 0 or has_og_img == 0:
        add_issue(&rep, "WARN", "seo", page_path, 1, "incomplete Open Graph tags (og:title, og:description, og:image)")
    if h1_count == 0:
        add_issue(&rep, "WARN", "seo", page_path, 1, "missing <h1> heading")
    elif h1_count > 1:
        add_issue(&rep, "WARN", "seo", page_path, h1_line, "multiple <h1> headings (" + str(h1_count) + " found)")

    pages.push(PageMeta(
        path: page_path,
        title: cc_trim(title_text),
        description: desc_text,
        ids: page_ids,
        incoming_links: 0
    ))

fn audit_sitemap_xml(&rep: AuditReport, sm_path: string):
    if path_exists(sm_path) == 0: return
    text := read_text(sm_path)
    p := str_cstr(text)
    n := len(text)
    mut pos := 0
    mut line := 1
    while pos < n:
        ch := ptr_read_u8(ptr_add(p, pos)) & 255
        if ch == 10: line += 1
        if ch == 60 and pos + 5 < n:
            if (ptr_read_u8(ptr_add(p, pos + 1)) & 255) == 108 and (ptr_read_u8(ptr_add(p, pos + 2)) & 255) == 111 and (ptr_read_u8(ptr_add(p, pos + 3)) & 255) == 99 and (ptr_read_u8(ptr_add(p, pos + 4)) & 255) == 62:
                pos += 5
                loc_line := line
                mut sb := strbuf_new(64)
                while pos < n and (ptr_read_u8(ptr_add(p, pos)) & 255) != 60:
                    lc := ptr_read_u8(ptr_add(p, pos)) & 255
                    if lc == 10: line += 1
                    strbuf_push_char(&sb, lc)
                    pos += 1
                loc := cc_trim(strbuf_finish(&sb))
                strbuf_free(&sb)
                if loc != "":
                    rep.sitemap_urls += 1
                    // Extract path after scheme://host
                    mut rel := loc
                    lp := str_cstr(loc)
                    ln := len(loc)
                    mut k := 0
                    mut slashes := 0
                    while k < ln:
                        if (ptr_read_u8(ptr_add(lp, k)) & 255) == 47:
                            slashes += 1
                            if slashes == 3:
                                mut rsb := strbuf_new(ln - k + 1)
                                strbuf_push_bytes(&rsb, ptr_add(lp, k), ln - k)
                                rel = strbuf_finish(&rsb)
                                strbuf_free(&rsb)
                                break
                        k += 1
                    r := resolve_local_url(rep.root_dir, sm_path, rel)
                    if r.is_external == 0 and r.ok == 0:
                        add_issue(&rep, "ERROR", "sitemap", sm_path, loc_line, "sitemap <loc> target not found on disk: " + loc)
                continue
        pos += 1
