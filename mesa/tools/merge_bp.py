#!/usr/bin/env python3
"""Add the generated modules that the AOSP Mesa Android.bp files do not define yet.
Existing blocks are never edited. Prints blocks whose name exists but whose body differs."""
import os, re, sys
gen, aosp, outd = sys.argv[1:4]

def blocks(text):
    # split into top-level blocks (module { ... }), keeping the header comment out
    res, i, n = [], 0, len(text)
    while i < n:
        m = re.compile(r'^([A-Za-z_][A-Za-z0-9_]*)\s*\{', re.M).search(text, i)
        if not m: break
        depth, j = 0, m.end() - 1
        while j < n:
            if text[j] == '{': depth += 1
            elif text[j] == '}':
                depth -= 1
                if depth == 0: break
            elif text[j] == '"':
                j = text.index('"', j + 1)
            j += 1
        res.append((m.group(1), text[m.start():j + 1]))
        i = j + 1
    return res

def name_of(b):
    m = re.search(r'^\s+name:\s*"([^"]+)"', b, re.M)
    return m.group(1) if m else None

aosp_names = {}
for root, _, files in os.walk(aosp):
    if 'hermetic' in root: continue
    if 'Android.bp' in files:
        p = os.path.join(root, 'Android.bp')
        for k, b in blocks(open(p).read()):
            n = name_of(b)
            if n: aosp_names[n] = (p, b)

KEEP = {'external_mesa3d_license'}
# pass 1: names whose generated body differs from the AOSP one get a radv_ prefix everywhere
gen_files = {}
for root, _, files in os.walk(gen):
    if 'Android.bp' in files:
        gen_files[os.path.relpath(root, gen)] = open(os.path.join(root, 'Android.bp')).read()
clash = set()
for rel, t in gen_files.items():
    for k, b in blocks(t):
        n = name_of(b)
        if n and n in aosp_names and n not in KEEP and not n.startswith('ps5radv_') \
           and re.sub(r'\s+', '', aosp_names[n][1]) != re.sub(r'\s+', '', b):
            clash.add(n)
for _ in range(3):
    changed = False
    for rel in gen_files:
        t = gen_files[rel]
        for n in sorted(clash, key=len, reverse=True):
            t2 = re.sub(r'"(:?)%s"' % re.escape(n), r'"\1ps5radv_%s"' % n, t)
            if t2 != t: t = t2; changed = True
        gen_files[rel] = t
    # second round: after renaming, newly renamed blocks might shadow others; stop when stable
    if not changed: break
added = differ = same = newfiles = 0
for rel, gtext in gen_files.items():
    root = os.path.join(gen, rel)
    target = os.path.join(outd, rel, 'Android.bp')
    os.makedirs(os.path.dirname(target), exist_ok=True)
    gb = blocks(gtext)
    ap = os.path.join(aosp, rel, 'Android.bp')
    if os.path.exists(ap):
        base = open(ap).read()
    else:
        base = None
        newfiles += 1
    add = []
    for k, b in gb:
        n = name_of(b)
        if n is None:
            if k == 'package' and base is None: add.append(b)
            continue
        if n in aosp_names:
            if re.sub(r'\s+', '', aosp_names[n][1]) == re.sub(r'\s+', '', b): same += 1
            else:
                differ += 1; print('DIFF', rel, n)
        else:
            add.append(b); added += 1
    if base is None:
        hdr = gtext[:gtext.index('package') if 'package' in gtext else 0]
        open(target, 'w').write(hdr + '\n\n'.join(add) + '\n')
    elif add:
        open(target, 'w').write(base.rstrip('\n') + '\n\n' + '\n\n'.join(add) + '\n')
print(f'new files {newfiles}, added blocks {added}, identical {same}, differing {differ}')
