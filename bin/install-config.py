#!/usr/bin/env python3
"""Validate installer JSON and emit shell-safe settings or selected step names."""
import json
import os
import re
import shlex
import sys

SETTING = re.compile(r'^[A-Z][A-Z0-9_]*$')
VARIABLE = re.compile(r'\$\{?([A-Z][A-Z0-9_]*)\}?')


def main():
    mode, filename, repo_dir = sys.argv[1:4]
    with open(filename, encoding='utf-8') as stream:
        config = json.load(stream)
    settings = config['settings']
    steps = config['steps']
    if not isinstance(settings, dict) or not isinstance(steps, dict):
        raise ValueError('settings and steps must be objects')
    values = dict(os.environ, REPO_DIR=repo_dir)
    for name, raw in settings.items():
        if not SETTING.fullmatch(name) or not isinstance(raw, str):
            raise ValueError('invalid setting: ' + name)
    resolving = set()

    def resolve(name):
        if name in resolving:
            raise ValueError('cyclic setting: ' + name)
        if name in settings and name not in resolved:
            resolving.add(name)
            value = os.environ.get(name, settings[name])
            value = VARIABLE.sub(replace, value)
            resolving.remove(name)
            resolved[name] = value
            return value
        if name in resolved:
            return resolved[name]
        if name in values:
            return values[name]
        raise ValueError('unknown variable $' + name)

    def replace(match):
        return resolve(match.group(1))

    resolved = {}
    for name in settings:
        resolve(name)
    if mode == 'shell':
        for name in settings:
            print(name + '=' + shlex.quote(resolved[name]))
    elif mode == 'steps':
        for name, selected in steps.items():
            if not isinstance(name, str) or not re.fullmatch(r'[a-z][a-z0-9-]*', name) or type(selected) is not bool:
                raise ValueError('invalid step: ' + str(name))
            if selected:
                print(name)
    else:
        raise ValueError('unknown mode: ' + mode)


if __name__ == '__main__':
    try:
        main()
    except (OSError, KeyError, ValueError, json.JSONDecodeError) as error:
        sys.exit('Invalid installer config: ' + str(error))
