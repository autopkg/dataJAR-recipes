"""
Helpers shared by the AutoPkg recipe linters.

Each linter imports these rather than carrying its own copy, whether it
runs on its own or is loaded by autopkg-linter.py.

This file must sit in the linters root, one level above each linter
folder. Run directly, a linter only has its own folder on sys.path, so
each one starts with a short shim that adds the parent folder before
importing from here. A linter copied out of the tree on its own fails
with ModuleNotFoundError.
"""

import fnmatch
import os
import sys
from pathlib import Path


def verify_environment() -> None:
    """Verify we're running in AutoPkg's Python environment.

    Calls sys.exit through the sys module at call time, because
    autopkg-linter.py swaps sys.exit while a linter runs. Don't change
    this to ``from sys import exit``.
    """
    autopkg_python = '/usr/local/autopkg/python'
    if not sys.executable.startswith('/usr/local/autopkg'):
        print("Error: This script should be run using AutoPkg's "
              "Python installation.")
        print(f"Please run this script using: {autopkg_python} "
              "<script_name.py>")
        sys.exit(1)


def clean_path(path: str) -> str:
    """Clean up path from drag and drop or manual entry."""
    path = path.strip().strip('"').strip("'")
    path = path.replace(r'\ ', ' ')
    path = path.rstrip(' ').rstrip('/')
    path = os.path.expanduser(path)
    return path


# Set by autopkg-linter.py --files. When not None, find_recipes() returns only
# these files instead of everything under the recipe directory.
_only_files: list[Path] | None = None


def set_only_files(files: list[str] | None) -> list[str]:
    """Restrict find_recipes() to the given files (None removes the limit).

    Returns the de-duplicated absolute paths now in force.
    """
    global _only_files
    if files is None:
        _only_files = None
        return []
    # De-duplicate by real path, but keep the abspath spelling (not
    # resolve()) so the paths stay comparable with the recipe directory the
    # suite derives from them.
    unique = {os.path.realpath(f): os.path.abspath(f) for f in reversed(files)}
    _only_files = [Path(p) for p in unique.values()]
    return [str(p) for p in _only_files]


def find_recipes(recipe_dir: str, pattern: str = "*.recipe*") -> list[Path]:
    """Find recipe files matching a glob pattern.

    Every linter finds its recipes through this, so a --files run limits all
    of them the same way. Without a file limit it searches recipe_dir
    recursively.
    """
    if _only_files is None:
        found = Path(recipe_dir).rglob(pattern)
    else:
        found = (f for f in _only_files
                 if fnmatch.fnmatch(f.name, pattern))
    return sorted({f for f in found if f.is_file()})
