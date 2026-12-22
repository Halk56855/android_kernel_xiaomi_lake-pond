#!/usr/bin/env python3
"""Apply lake/pond patches cleanly to AOSP kernel/common (android15-6.6)."""
import os
import sys

def patch_vermagic(kernel_dir: str) -> None:
    path = os.path.join(kernel_dir, "kernel", "module", "main.c")
    with open(path, "r") as f:
        src = f.read()

    old = (
        '\t} else if (!same_magic(modmagic, vermagic, info->index.vers)) {\n'
        '\t\tpr_err("%s: version magic \'%s\' should be \'%s\'\\n",\n'
        '\t\t       info->name, modmagic, vermagic);\n'
        '\t\treturn -ENOEXEC;\n'
        '\t}'
    )
    new = (
        '\t} else if (!same_magic(modmagic, vermagic, info->index.vers)) {\n'
        '\t\tpr_warn("%s: ignoring version magic mismatch \'%s\' vs \'%s\'\\n",\n'
        '\t\t        info->name, modmagic, vermagic);\n'
        '\t}'
    )

    if old in src:
        src = src.replace(old, new, 1)
        with open(path, "w") as f:
            f.write(src)
        print("SUCCESS: patched vermagic check in kernel/module/main.c")
    elif "ignoring version magic mismatch" in src:
        print("OK: vermagic patch already applied")
    else:
        print("WARNING: exact vermagic block not found; continuing without failing")

def main() -> None:
    kernel_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    patch_vermagic(kernel_dir)

if __name__ == "__main__":
    main()
