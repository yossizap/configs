#!/usr/bin/env python3
"""Render the selected Conda-base pip requirements from installer steps."""
import argparse
import json
import os
import tempfile
from pathlib import Path


def render(config, requirements_dir):
    steps = config['steps']
    settings = config['settings']
    lines = ['# Generated from selected configs installer groups.']
    for path in sorted(requirements_dir.glob('requirements-*.txt')):
        group = path.stem[len('requirements-'):]
        if group in ('base', 'selected'):
            continue
        if group not in steps:
            raise ValueError('Requirements have no installer step: ' + group)
        if type(steps[group]) is not bool:
            raise ValueError('Invalid step selection: ' + group)
        if not steps[group]:
            continue
        if group == 'completion' and os.environ.get(
                'INSTALL_COMPLETION_TOOLS', settings.get('INSTALL_COMPLETION_TOOLS')) == 'false':
            continue
        lines.extend(('', '# ' + group, *path.read_text(encoding='utf-8').splitlines()))
    return '\n'.join(lines) + '\n'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('config', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    config = json.loads(args.config.read_text(encoding='utf-8'))
    content = render(config, Path(__file__).resolve().parents[1] / 'conda')
    args.output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile('w', encoding='utf-8', dir=str(args.output.parent),
                                     prefix='.requirements-', delete=False) as stream:
        stream.write(content)
        temporary = Path(stream.name)
    os.replace(temporary, args.output)
    print(args.output)


if __name__ == '__main__':
    main()
