#!/usr/bin/env python3
"""Keep Anavim's Treesitter declaration compatible with its legacy setup."""
from pathlib import Path
import sys

OLD = "use {'nvim-treesitter/nvim-treesitter', run = ':TSUpdate'}"
NEW = "use {'nvim-treesitter/nvim-treesitter', branch = 'master', run = ':TSUpdate'}"


def main():
    path = Path(sys.argv[1])
    content = path.read_text()
    if NEW in content:
        return
    if content.count(OLD) != 1:
        raise SystemExit('Anavim Treesitter declaration changed: ' + str(path))
    path.write_text(content.replace(OLD, NEW))


if __name__ == '__main__':
    main()
