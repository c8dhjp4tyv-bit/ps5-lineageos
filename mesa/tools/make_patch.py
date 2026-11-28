#!/usr/bin/env python3
"""Build hermetic/android/patches/ps5_radv_fixups.patch from edit rules applied to the generated output (out-radv)."""
import os, subprocess, tempfile, sys
root = os.path.expanduser('~/ps5/android/mesa-work')
gen = root + '/out-radv'
pdir = root + '/mesa3d/hermetic/android/patches'
APPEND = '__append__'
rules = {
 'src/amd/registers/Android.bp': [(
  '    name: "makeregheader_py_binary",\n    main: "makeregheader.py",\n    srcs: [\n        "makeregheader.py",',
  '    name: "makeregheader_py_binary",\n    main: "makeregheader.py",\n    srcs: [\n        "makeregheader.py",\n        "regdb.py",')],
 'src/amd/common/Android.bp': [
  ('    name: "gfx10_format_table_py_binary",\n    main: "gfx10_format_table.py",\n    srcs: [\n        ":registers_egdb.py",',
   '    name: "gfx10_format_table_py_binary",\n    main: "gfx10_format_table.py",\n    srcs: [\n        ":registers_egdb.py",\n        ":ps5radv_u_format_parse.py",'),
  ('    name: "sid_tables_py_binary",\n    main: "sid_tables.py",\n    srcs: [\n        "sid_tables.py",',
   '    name: "sid_tables_py_binary",\n    main: "sid_tables.py",\n    srcs: [\n        ":registers_egdb.py",\n        "sid_tables.py",')],
 'src/util/format/Android.bp': [(APPEND,
  '\nfilegroup {\n    name: "ps5radv_u_format_parse.py",\n    srcs: [\n        "u_format_parse.py",\n    ],\n}\n')],
 'src/vulkan/runtime/bvh/Android.bp': [(APPEND,
  '\nfilegroup {\n    name: "ps5radv_vk_bvh_extra",\n    srcs: [\n        "leaf.h",\n        "vk_build_interface.h",\n        "vk_debug.h",\n    ],\n}\n')],
 'src/amd/vulkan/bvh/Android.bp': [(
  '        ":bvh_includes",\n',
  '        ":bvh_includes",\n        ":ps5radv_vk_bvh_extra",\n        ":vk_bvh_includes",\n        ":ps5radv_amd_bvh_headers",\n'),
  (APPEND, '\nfilegroup {\n    name: "ps5radv_amd_bvh_headers",\n    srcs: [\n        "*.h",\n    ],\n}\n')],
 'Android.bp': [
  ('    name: "mesa3d_ps5_radv_c_project_args",\n    vendor: true,\n    cflags: [\n',
   '    name: "mesa3d_ps5_radv_c_project_args",\n    vendor: true,\n    cflags: [\n        "-Wno-error",\n'),
  ('    name: "mesa3d_ps5_radv_cpp_project_args",\n    vendor: true,\n    cppflags: [\n',
   '    name: "mesa3d_ps5_radv_cpp_project_args",\n    vendor: true,\n    cppflags: [\n        "-Wno-error",\n        "-Wno-missing-prototypes",\n')],
}
t = tempfile.mkdtemp(); out = ''
for f, edits in rules.items():
    s = open(f'{gen}/{f}').read(); a = s
    for old, new in edits:
        if old == APPEND: s = s.rstrip('\n') + '\n' + new
        else:
            assert old in s, (f, old[:60]); s = s.replace(old, new)
    for side, text in (('a', a), ('b', s)):
        p = f'{t}/{side}/{f}'; os.makedirs(os.path.dirname(p), exist_ok=True); open(p, 'w').write(text)
    out += subprocess.run(['diff', '-u', f'a/{f}', f'b/{f}'], cwd=t, capture_output=True, text=True).stdout
for old in os.listdir(pdir): os.remove(f'{pdir}/{old}')
open(pdir + '/ps5_radv_fixups.patch', 'w').write(out)
print('hunks:', out.count('\n@@ ') )
