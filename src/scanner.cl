// Path helpers, recursive directory walker, and file size utilities for cluster-crawl
import std.fs
import std.strbuf
import std.sysutil

fn cc_lower(s: string) -> string:
    n := len(s)
    p := str_cstr(s)
    mut sb := strbuf_new(n + 1)
    mut i := 0
    while i < n:
        c := ptr_read_u8(ptr_add(p, i)) & 255
        if c >= 65 and c <= 90:
            strbuf_push_char(&sb, c + 32)
        else:
            strbuf_push_char(&sb, c)
        i += 1
    res := strbuf_finish(&sb)
    strbuf_free(&sb)
    return res

fn cc_trim(s: string) -> string:
    n := len(s)
    p := str_cstr(s)
    mut a := 0
    while a < n:
        c := ptr_read_u8(ptr_add(p, a)) & 255
        if c != 32 and c != 9 and c != 10 and c != 13: break
        a += 1
    mut b := n - 1
    while b >= a:
        c := ptr_read_u8(ptr_add(p, b)) & 255
        if c != 32 and c != 9 and c != 10 and c != 13: break
        b -= 1
    if b < a: return ""
    mut sb := strbuf_new(b - a + 2)
    strbuf_push_bytes(&sb, ptr_add(p, a), b - a + 1)
    res := strbuf_finish(&sb)
    strbuf_free(&sb)
    return res

fn cc_starts_with(s: string, pref: string) -> int:
    if len(s) < len(pref): return 0
    sp := str_cstr(s)
    pp := str_cstr(pref)
    mut i := 0
    while i < len(pref):
        if (ptr_read_u8(ptr_add(sp, i)) & 255) != (ptr_read_u8(ptr_add(pp, i)) & 255):
            return 0
        i += 1
    return 1

fn cc_ends_with_ci(s: string, suf: string) -> int:
    ls := cc_lower(s)
    if len(ls) < len(suf): return 0
    off := len(ls) - len(suf)
    lp := str_cstr(ls)
    sp := str_cstr(suf)
    mut i := 0
    while i < len(suf):
        if (ptr_read_u8(ptr_add(lp, off + i)) & 255) != (ptr_read_u8(ptr_add(sp, i)) & 255):
            return 0
        i += 1
    return 1

fn cc_join_path(a: string, b: string) -> string:
    if a == "" or a == ".": return b
    if b == "": return a
    last := ptr_read_u8(ptr_add(str_cstr(a), len(a) - 1)) & 255
    if last == 47:
        return a + b
    return a + "/" + b

fn cc_dirname(path: string) -> string:
    n := len(path)
    p := str_cstr(path)
    mut i := n - 1
    while i >= 0:
        if (ptr_read_u8(ptr_add(p, i)) & 255) == 47:
            if i == 0: return "/"
            mut sb := strbuf_new(i + 1)
            strbuf_push_bytes(&sb, p, i)
            res := strbuf_finish(&sb)
            strbuf_free(&sb)
            return res
        i -= 1
    return ""

fn cc_strip_trailing_slash(s: string) -> string:
    n := len(s)
    if n <= 1: return s
    p := str_cstr(s)
    if (ptr_read_u8(ptr_add(p, n - 1)) & 255) == 47:
        mut sb := strbuf_new(n)
        strbuf_push_bytes(&sb, p, n - 1)
        res := strbuf_finish(&sb)
        strbuf_free(&sb)
        return res
    return s

fn cc_file_size(path: string) -> int:
    fd := sys_posix_open_ro(path)
    if fd < 0: return -1
    sz := sys_posix_lseek(fd, 0, 2)
    _c := sys_posix_close(fd)
    return sz

fn cc_str_contains(hay: string, needle: string) -> int:
    hn := len(hay)
    nn := len(needle)
    if nn == 0: return 1
    if nn > hn: return 0
    hp := str_cstr(hay)
    np := str_cstr(needle)
    mut i := 0
    while i <= hn - nn:
        mut j := 0
        while j < nn and (ptr_read_u8(ptr_add(hp, i + j)) & 255) == (ptr_read_u8(ptr_add(np, j)) & 255):
            j += 1
        if j == nn: return 1
        i += 1
    return 0

fn cc_is_ignored(target: string, ignores: vector[string]) -> int:
    mut i := 0
    while i < ignores.len():
        if ignores[i] != "" and cc_str_contains(target, ignores[i]) != 0:
            return 1
        i += 1
    return 0

fn cc_collect_files(dir: string, &html_files: vector[string], &css_files: vector[string], &all_files: vector[string]):
    entries := list_dir(dir)
    mut i := 0
    while i < entries.len():
        name := entries[i]
        if name != "." and name != "..":
            full := cc_join_path(dir, name)
            if dir_exists(full) != 0:
                cc_collect_files(full, &html_files, &css_files, &all_files)
            else:
                all_files.push(full)
                if cc_ends_with_ci(name, ".html") != 0 or cc_ends_with_ci(name, ".htm") != 0:
                    html_files.push(full)
                elif cc_ends_with_ci(name, ".css") != 0:
                    css_files.push(full)
        i += 1
