# Conda base

`environment-base.yml` states the intended Python minor version and basic Conda tools. `requirements-base.txt` lists the selected Python tool groups, while the group files pin the direct packages the installer puts in base. The installer activates only the groups selected in `install-config.json`; running the aggregate requirements file installs every Python group. Keep project dependencies and their locks in their owning repositories.

Update an existing base without pruning other packages:

```sh
conda env update -n base -f conda/environment-base.yml
"$HOME/miniconda3/bin/python" -m pip install --break-system-packages -r conda/requirements-base.txt
"$HOME/miniconda3/bin/python" -m pip check
```

The versions in the committed files are direct requirements. A dated local snapshot captures the complete resolved state, including transitive versions:

```sh
bash conda/snapshot-base.sh
```

Snapshots are written under `~/.local/state/configs/conda-snapshots/`. Keep them outside Git because they can contain local package URLs. `conda-explicit.txt` recreates the Conda packages on a compatible platform when those package URLs remain available. `pip-packages.txt` records packages Conda identifies as installed from PyPI. `packages.json` preserves the full inventory. Rebuilding the base is a two-stage operation: restore Conda packages, then install `pip-packages.txt` with the base Python and `--break-system-packages`, then run `pip check`. An environment spec alone does not promise an exact rebuild. Preserve the old base until the replacement has been checked.

The installer writes an `EXTERNALLY-MANAGED` marker into Conda base. Ordinary `pip install` commands then fail with a message explaining how to update the selected groups. The installer uses `--break-system-packages` only for its pinned group requirements. The marker applies to base and does not prevent pip installs in named Conda environments. Re-run `bash install.sh --step conda` after a Python minor-version upgrade to recreate the marker.
