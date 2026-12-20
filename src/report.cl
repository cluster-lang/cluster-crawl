// Text, JSON, and HTML report formatters for cluster-crawl
import std.strbuf

fn rep_json_escape(&sb: StrBuf, s: string):
    strbuf_push_char(&sb, 34)
    p := str_cstr(s)
    n := len(s)
    mut i := 0
    while i < n:
        c := ptr_read_u8(ptr_add(p, i)) & 255
        if c == 34: strbuf_push(&sb, "\\\"")
        elif c == 92: strbuf_push(&sb, "\\\\")
        elif c == 10: strbuf_push(&sb, "\\n")
        elif c == 13: strbuf_push(&sb, "\\r")
        elif c == 9: strbuf_push(&sb, "\\t")
        else: strbuf_push_char(&sb, c)
        i += 1
    strbuf_push_char(&sb, 34)

fn rep_html_escape(&sb: StrBuf, s: string):
    p := str_cstr(s)
    n := len(s)
    mut i := 0
    while i < n:
        c := ptr_read_u8(ptr_add(p, i)) & 255
        if c == 38: strbuf_push(&sb, "&amp;")
        elif c == 60: strbuf_push(&sb, "&lt;")
        elif c == 62: strbuf_push(&sb, "&gt;")
        elif c == 34: strbuf_push(&sb, "&quot;")
        else: strbuf_push_char(&sb, c)
        i += 1

fn format_report_text(rep: AuditReport, show_ext: int) -> string:
    mut sb := strbuf_new(1024)
    strbuf_push(&sb, "cluster-crawl audit: " + rep.root_dir + "\n")
    strbuf_push(&sb, "Pages scanned:  " + str(rep.pages_scanned) + "\n")
    strbuf_push(&sb, "Links checked:  " + str(rep.links_checked) + "\n")
    strbuf_push(&sb, "Images checked: " + str(rep.images_checked) + "\n")
    if rep.sitemap_urls > 0:
        strbuf_push(&sb, "Sitemap URLs:   " + str(rep.sitemap_urls) + "\n")
    strbuf_push(&sb, "Errors:         " + str(rep.errors) + "\n")
    strbuf_push(&sb, "Warnings:       " + str(rep.warnings) + "\n")

    if rep.issues.len() > 0:
        strbuf_push(&sb, "\nIssues:\n")
        mut i := 0
        while i < rep.issues.len():
            iss := rep.issues[i]
            strbuf_push(&sb, "  [" + iss.severity + "] (" + iss.category + ") " + iss.file + ":" + str(iss.line) + " - " + iss.message + "\n")
            i += 1
    else:
        strbuf_push(&sb, "\n[OK] Zero broken links, missing alt attributes, oversized images, or SEO issues!\n")

    if show_ext != 0 and rep.external_links.len() > 0:
        strbuf_push(&sb, "\nExternal URLs (" + str(rep.external_links.len()) + "):\n")
        mut i := 0
        while i < rep.external_links.len():
            strbuf_push(&sb, "  - " + rep.external_links[i] + "\n")
            i += 1

    res := strbuf_finish(&sb)
    strbuf_free(&sb)
    return res

fn format_report_json(rep: AuditReport) -> string:
    mut sb := strbuf_new(1024)
    strbuf_push(&sb, "{\"root\":")
    rep_json_escape(&sb, rep.root_dir)
    strbuf_push(&sb, ",\"pages_scanned\":" + str(rep.pages_scanned))
    strbuf_push(&sb, ",\"links_checked\":" + str(rep.links_checked))
    strbuf_push(&sb, ",\"images_checked\":" + str(rep.images_checked))
    strbuf_push(&sb, ",\"sitemap_urls\":" + str(rep.sitemap_urls))
    strbuf_push(&sb, ",\"errors\":" + str(rep.errors))
    strbuf_push(&sb, ",\"warnings\":" + str(rep.warnings))
    strbuf_push(&sb, ",\"issues\":[")
    mut i := 0
    while i < rep.issues.len():
        if i > 0: strbuf_push_char(&sb, 44)
        iss := rep.issues[i]
        strbuf_push(&sb, "{\"severity\":"); rep_json_escape(&sb, iss.severity)
        strbuf_push(&sb, ",\"category\":"); rep_json_escape(&sb, iss.category)
        strbuf_push(&sb, ",\"file\":"); rep_json_escape(&sb, iss.file)
        strbuf_push(&sb, ",\"line\":" + str(iss.line))
        strbuf_push(&sb, ",\"message\":"); rep_json_escape(&sb, iss.message)
        strbuf_push_char(&sb, 125)
        i += 1
    strbuf_push(&sb, "],\"external_links\":[")
    i = 0
    while i < rep.external_links.len():
        if i > 0: strbuf_push_char(&sb, 44)
        rep_json_escape(&sb, rep.external_links[i])
        i += 1
    strbuf_push(&sb, "]}\n")
    res := strbuf_finish(&sb)
    strbuf_free(&sb)
    return res

fn format_report_html(rep: AuditReport) -> string:
    mut sb := strbuf_new(2048)
    strbuf_push(&sb, "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><title>cluster-crawl Audit Report</title>")
    strbuf_push(&sb, "<style>body{font-family:system-ui,sans-serif;max-width:1040px;margin:2rem auto;padding:0 1rem;color:#111}h1{margin-bottom:.25rem}.grid{display:grid;grid-template-columns:repeat(5,1fr);gap:.75rem;margin:1rem 0}.card{border:1px solid #e5e7eb;border-radius:8px;padding:.75rem;background:#f9fafb}.num{font-size:1.4rem;font-weight:700}table{width:100%;border-collapse:collapse;margin-top:1rem}th,td{text-align:left;padding:.5rem .6rem;border-bottom:1px solid #e5e7eb;font-size:.9rem}.err{color:#b91c1c;font-weight:700}.warn{color:#b45309;font-weight:700}</style></head><body>")
    strbuf_push(&sb, "<h1>cluster-crawl Audit Report</h1><p>Root: <code>")
    rep_html_escape(&sb, rep.root_dir)
    strbuf_push(&sb, "</code></p><div class=\"grid\">")
    strbuf_push(&sb, "<div class=\"card\"><div>Pages</div><div class=\"num\">" + str(rep.pages_scanned) + "</div></div>")
    strbuf_push(&sb, "<div class=\"card\"><div>Links</div><div class=\"num\">" + str(rep.links_checked) + "</div></div>")
    strbuf_push(&sb, "<div class=\"card\"><div>Images</div><div class=\"num\">" + str(rep.images_checked) + "</div></div>")
    strbuf_push(&sb, "<div class=\"card\"><div>Errors</div><div class=\"num err\">" + str(rep.errors) + "</div></div>")
    strbuf_push(&sb, "<div class=\"card\"><div>Warnings</div><div class=\"num warn\">" + str(rep.warnings) + "</div></div></div>")
    if rep.issues.len() == 0:
        strbuf_push(&sb, "<p><strong>[OK]</strong> No issues found.</p>")
    else:
        strbuf_push(&sb, "<table><thead><tr><th>Severity</th><th>Category</th><th>Location</th><th>Message</th></tr></thead><tbody>")
        mut i := 0
        while i < rep.issues.len():
            iss := rep.issues[i]
            cls := if iss.severity == "ERROR": "err" else: "warn"
            strbuf_push(&sb, "<tr><td class=\"" + cls + "\">" + iss.severity + "</td><td>")
            rep_html_escape(&sb, iss.category)
            strbuf_push(&sb, "</td><td><code>")
            rep_html_escape(&sb, iss.file + ":" + str(iss.line))
            strbuf_push(&sb, "</code></td><td>")
            rep_html_escape(&sb, iss.message)
            strbuf_push(&sb, "</td></tr>")
            i += 1
        strbuf_push(&sb, "</tbody></table>")
    strbuf_push(&sb, "</body></html>\n")
    res := strbuf_finish(&sb)
    strbuf_free(&sb)
    return res
