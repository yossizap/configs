#!/usr/bin/env python3
"""Small ncurses editor for install-config.json. Exit 0 to run Bash installer."""
import curses
import json
import os
import sys
import tempfile
from pathlib import Path
from picker_ui import draw_panel_border


PACKAGE_GROUP = 'Packages / deps'
PACKAGE_STEPS = frozenset((
    'common', 'yocto', 'build-tools', 'quality', 'hardware', 'diagnostics', 'gef',
    'kcachegrind', 'completion', 'extra-tools', 'code-search', 'pcb', 'pcb-3d',
    'pcb-review',
))


def step_entries(steps, expanded):
    """Return visible step rows, keeping each package step independently editable."""
    entries = []
    grouped = [(name, selected) for name, selected in steps.items()
               if name in PACKAGE_STEPS]
    inserted = False
    for name, selected in steps.items():
        if name in PACKAGE_STEPS:
            if not inserted:
                entries.append((PACKAGE_GROUP, grouped, 'group'))
                if expanded:
                    entries.extend((child, enabled, 'step') for child, enabled in grouped)
                inserted = True
        else:
            entries.append((name, selected, 'step'))
    return entries


def save(path, config):
    with tempfile.NamedTemporaryFile('w', encoding='utf-8', dir=str(path.parent),
                                     prefix='.install-config-', delete=False) as stream:
        json.dump(config, stream, indent=2)
        stream.write('\n')
        temporary = Path(stream.name)
    temporary.chmod(path.stat().st_mode & 0o777)
    os.replace(str(temporary), str(path))


def edit_value(screen, label, old):
    height, width = screen.getmaxyx()
    screen.move(height - 3, 0)
    screen.clrtoeol()
    screen.move(height - 2, 0)
    screen.clrtoeol()
    screen.addnstr(height - 3, 0, label + ' (current: ' + old + ')', width - 1)
    screen.addnstr(height - 2, 0, 'New value (blank keeps current): ', width - 1)
    screen.move(height - 1, 0)
    screen.clrtoeol()
    screen.refresh()
    curses.echo()
    try:
        text = screen.getstr(height - 1, 0, width - 2)
    finally:
        curses.noecho()
    return text.decode('utf-8').strip() or old


def run(screen, path, config):
    curses.curs_set(0)
    screen.keypad(True)
    pane = 0
    packages_expanded = False
    index = [0, 0]
    offset = [0, 0]
    message = 'Space toggles a step or expands a group. Tab switches panes.'
    while True:
        height, width = screen.getmaxyx()
        screen.erase()
        if height < 10 or width < 62:
            screen.addnstr(0, 0, 'Terminal must be at least 62x10. Resize or press q.', width - 1)
            screen.refresh()
            if screen.getch() in (ord('q'), 27):
                return False
            continue
        columns = [('Install steps', step_entries(config['steps'], packages_expanded)),
                   ('Settings', list(config['settings'].items()))]
        split = width // 2
        screen.addnstr(0, 0, 'Configs installer  |  ' + str(path), width - 1, curses.A_BOLD)
        for part, (heading, entries) in enumerate(columns):
            left = 0 if part == 0 else split
            size = split - 1 if part == 0 else width - split - 1
            draw_panel_border(screen, 2, left, height - 5, size + 1, heading, part == pane)
            visible = height - 7
            index[part] = min(index[part], len(entries) - 1)
            offset[part] = min(offset[part], index[part])
            if index[part] >= offset[part] + visible:
                offset[part] = index[part] - visible + 1
            for line, entry in enumerate(entries[offset[part]:offset[part] + visible]):
                row = offset[part] + line
                if part == 0:
                    name, value, kind = entry
                    if kind == 'group':
                        count = sum(bool(selected) for _, selected in value)
                        label = ('[-] ' if packages_expanded else '[+] ') + name + ' (' + str(count) + '/' + str(len(value)) + ')'
                    else:
                        label = ('  ' if name in PACKAGE_STEPS else '') + ('[x] ' if value else '[ ] ') + name
                else:
                    name, value = entry
                    label = name + ': ' + str(value)
                attr = curses.A_REVERSE if part == pane and row == index[part] else 0
                screen.addnstr(3 + line, left + 1, label, size - 2, attr)
        screen.addnstr(height - 3, 0, message, width - 1)
        screen.addnstr(height - 1, 0, 'Arrows move  Tab pane  Space toggle/group  Enter edit/group  s save  r run  q quit', width - 1, curses.A_BOLD)
        screen.refresh()
        key = screen.getch()
        entries = columns[pane][1]
        if key in (ord('q'), 27):
            return False
        if key in (9, curses.KEY_BTAB):
            pane = 1 - pane
        elif key in (curses.KEY_UP, ord('k')):
            index[pane] = max(0, index[pane] - 1)
        elif key in (curses.KEY_DOWN, ord('j')):
            index[pane] = min(len(entries) - 1, index[pane] + 1)
        elif pane == 0 and key in (ord(' '), 10, 13, curses.KEY_ENTER):
            name, _, kind = entries[index[pane]]
            if kind == 'group':
                packages_expanded = not packages_expanded
            elif key == ord(' '):
                config['steps'][name] = not config['steps'][name]
        elif key in (10, 13, curses.KEY_ENTER) and pane == 1:
            name, value = entries[index[pane]]
            curses.curs_set(1)
            config['settings'][name] = edit_value(screen, name, value)
            curses.curs_set(0)
        elif key == ord('s'):
            save(path, config)
            message = 'Saved ' + str(path)
        elif key == ord('r'):
            save(path, config)
            return True


def main():
    path = Path(sys.argv[1]).expanduser().resolve()
    with path.open(encoding='utf-8') as stream:
        config = json.load(stream)
    if not isinstance(config.get('steps'), dict) or not isinstance(config.get('settings'), dict):
        sys.exit('Invalid installer config: expected settings and steps objects')
    should_run = curses.wrapper(run, path, config)
    return 0 if should_run else 1


if __name__ == '__main__':
    sys.exit(main())
