#!/usr/bin/env python3
"""Install repository Herdr bindings without replacing personal settings."""

import pathlib
import re
import sys

source = pathlib.Path(sys.argv[1]).read_text()
target = pathlib.Path(sys.argv[2])
if not target.exists():
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(source)
    sys.exit(0)

content = target.read_text()
key_names = ("prefix", "detach", "settings", "next_tab", "split_horizontal")
section = re.search(r"(?m)^\[keys\]\s*$", content)
if section is None:
    content += "\n[keys]\n"
    section = re.search(r"(?m)^\[keys\]\s*$", content)
end = re.search(r"(?m)^\[", content[section.end():])
end_pos = section.end() + end.start() if end else len(content)
prefix, keys, suffix = content[:section.end()], content[section.end():end_pos], content[end_pos:]
for direction in ("left", "down", "up", "right"):
    old = (f'resize_pane_{direction} = ["prefix+alt+{direction}", '
           f'"prefix+ctrl+{direction}"]')
    keys = keys.replace(old + "\n", "")
for name in key_names:
    value = re.search(rf"(?m)^{name}\s*=.*$", source).group()
    pattern = rf"(?m)^{name}\s*=.*$"
    if re.search(pattern, keys):
        keys = re.sub(pattern, lambda _: value, keys, count=1)
    else:
        keys += "\n" + value
content = prefix + keys.rstrip("\n") + "\n\n" + suffix.lstrip("\n")
if not re.search(r'(?m)^key\s*=\s*"prefix\+\]"\s*$', content):
    content += "\n" + source[source.index("[[keys.command]]"):]
target.write_text(content)
