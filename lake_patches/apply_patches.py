#!/usr/bin/env python3
"""Apply lake/pond patches cleanly to AOSP kernel/common (android15-6.6)."""
import os
import re
import sys


def patch_vermagic(kernel_dir: str) -> None:
    path = os.path.join(kernel_dir, "kernel", "module", "main.c")
    if not os.path.exists(path):
        print(f"WARNING: {path} not found; continuing without failing")
        return

    with open(path, "r", encoding="utf-8") as f:
        src = f.read()

    old = (
        "\t} else if (!same_magic(modmagic, vermagic, info->index.vers)) {\n"
        "\t\tpr_err(\"%s: version magic '%s' should be '%s'\\n\",\n"
        "\t\t       info->name, modmagic, vermagic);\n"
        "\t\treturn -ENOEXEC;\n"
        "\t}"
    )
    new = (
        "\t} else if (!same_magic(modmagic, vermagic, info->index.vers)) {\n"
        "\t\tpr_warn(\"%s: ignoring version magic mismatch '%s' vs '%s'\\n\",\n"
        "\t\t        info->name, modmagic, vermagic);\n"
        "\t}"
    )

    if old in src:
        src = src.replace(old, new, 1)
        with open(path, "w", encoding="utf-8") as f:
            f.write(src)
        print("SUCCESS: patched vermagic check in kernel/module/main.c")
        return

    if "ignoring version magic mismatch" in src:
        print("OK: vermagic patch already applied")
        return

    pattern = re.compile(
        r"(\}\s*else\s+if\s*\(!same_magic\([^)]+\)\)\s*\{\s*)"
        r"pr_err\([^\n;]*version magic[^\n;]*;\s*"
        r"return\s+-ENOEXEC;\s*"
        r"(\})",
        re.MULTILINE,
    )
    replacement = (
        r"\1"
        r'pr_warn("%s: ignoring version magic mismatch \'%s\' vs \'%s\'\\n", '
        r"info->name, modmagic, vermagic);\n\t\t"
        r"\2"
    )
    new_src, count = pattern.subn(replacement, src, count=1)
    if count > 0:
        with open(path, "w", encoding="utf-8") as f:
            f.write(new_src)
        print("SUCCESS: patched vermagic check via fallback pattern in kernel/module/main.c")
    else:
        print("WARNING: exact vermagic block not found; continuing without failing")


def main() -> None:
    kernel_dir = sys.argv[1] if len(sys.argv) > 1 else "."
    patch_vermagic(kernel_dir)


if __name__ == "__main__":
    main()
