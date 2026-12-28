#!/usr/bin/env bash
set -euo pipefail

KERNEL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="${EXT_DIR:-$(dirname "$KERNEL_DIR")/_kernel_ext}"

ROOT_IMPL="${ROOT_IMPL:-kernelsu-next}"
ROOT_REF="${ROOT_REF:-${FINASU_REF:-latest}}"
ROOT_URL="${ROOT_URL:-${FINASU_URL:-}}"
ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-${FINASU_REPO_SLUG:-}}"
ROOT_FALLBACK_REF="${ROOT_FALLBACK_REF:-main}"

case "$ROOT_IMPL" in
    finasu)
        ROOT_URL="${ROOT_URL:-https://github.com/LyraVoid/FinaSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-LyraVoid/FinaSU}"
        ROOT_FALLBACK_REF="v2.2.1"
        ;;
    kernelsu)
        ROOT_URL="${ROOT_URL:-https://github.com/tiann/KernelSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-tiann/KernelSU}"
        ROOT_FALLBACK_REF="main"
        ;;
    kernelsu-next)
        ROOT_URL="${ROOT_URL:-https://github.com/KernelSU-Next/KernelSU-Next.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-KernelSU-Next/KernelSU-Next}"
        ROOT_FALLBACK_REF="next"
        ;;
    bakasu)
        ROOT_URL="${ROOT_URL:-https://github.com/Bakasu-Project/BakaSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-Bakasu-Project/BakaSU}"
        ROOT_FALLBACK_REF="main"
        ;;
    suki-su-ultra)
        ROOT_URL="${ROOT_URL:-https://github.com/SukiSU-Ultra/SukiSU-Ultra.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-SukiSU-Ultra/SukiSU-Ultra}"
        ROOT_FALLBACK_REF="main"
        ;;
    kowsu)
        ROOT_URL="${ROOT_URL:-https://github.com/KowSU/KowSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-KowSU/KowSU}"
        ROOT_FALLBACK_REF="main"
        ;;
    *)
        echo "ERROR: Unsupported ROOT_IMPL='$ROOT_IMPL'" >&2
        exit 1
        ;;
esac

SUSFS_URL="${SUSFS_URL:-https://gitlab.com/simonpunk/susfs4ksu.git}"
SUSFS_PROJECT_PATH="${SUSFS_PROJECT_PATH:-simonpunk/susfs4ksu}"
SUSFS_REF="${SUSFS_REF:-latest}"

# افتراضياً 0 لحماية كل المنفذات؛ فعّله لـ finasu فقط عند اختبار البناء مع SUSFS v2.4.0
if [ "$ROOT_IMPL" = "finasu" ]; then
    ALLOW_MISSING_FUSE_SUSFS_HOOK="${ALLOW_MISSING_FUSE_SUSFS_HOOK:-1}"
else
    ALLOW_MISSING_FUSE_SUSFS_HOOK="0"
fi

WILDKERNELS_URL="${WILDKERNELS_URL:-https://github.com/WildKernels/kernel_patches.git}"
WILDKERNELS_REPO_SLUG="${WILDKERNELS_REPO_SLUG:-WildKernels/kernel_patches}"
WILDKERNELS_REF="${WILDKERNELS_REF:-latest}"
APPLY_WILDKERNELS_UNICODE_FIX="${APPLY_WILDKERNELS_UNICODE_FIX:-1}"
APPLY_WILDKERNELS_HIDE_ADB="${APPLY_WILDKERNELS_HIDE_ADB:-0}"

NOMOUNT_URL="${NOMOUNT_URL:-https://github.com/maxsteeel/nomount.git}"
NOMOUNT_REPO_SLUG="${NOMOUNT_REPO_SLUG:-maxsteeel/nomount}"
NOMOUNT_REF="${NOMOUNT_REF:-latest}"
APPLY_NOMOUNT="${APPLY_NOMOUNT:-0}"

BASEBAND_GUARD_URL="${BASEBAND_GUARD_URL:-https://github.com/vc-teahouse/Baseband-guard.git}"
BASEBAND_GUARD_REPO_SLUG="${BASEBAND_GUARD_REPO_SLUG:-vc-teahouse/Baseband-guard}"
BASEBAND_GUARD_REF="${BASEBAND_GUARD_REF:-latest}"
APPLY_BASEBAND_GUARD="${APPLY_BASEBAND_GUARD:-0}"

DROIDSPACES_URL="${DROIDSPACES_URL:-https://github.com/ravindu644/Droidspaces-OSS.git}"
DROIDSPACES_REPO_SLUG="${DROIDSPACES_REPO_SLUG:-ravindu644/Droidspaces-OSS}"
DROIDSPACES_REF="${DROIDSPACES_REF:-latest}"
FETCH_DROIDSPACES="${FETCH_DROIDSPACES:-0}"

APPLY_FORCE_MODULE_VERSION="${APPLY_FORCE_MODULE_VERSION:-0}"
CONFIG_PATH="${CONFIG_PATH:-}"
OUT_DIR="${OUT_DIR:-/home/runner/work/_temp/out-${ROOT_IMPL}}"

cd "$KERNEL_DIR"
mkdir -p "$EXT_DIR"

gh_auth_header() {
    if [ -n "${GH_TOKEN:-}" ]; then
        printf -- '-H\0Authorization: Bearer %s\0' "${GH_TOKEN}"
    elif [ -n "${GITHUB_TOKEN:-}" ]; then
        printf -- '-H\0Authorization: Bearer %s\0' "${GITHUB_TOKEN}"
    fi
}

resolve_latest_github_ref() {
    local repo_slug="$1"
    local fallback="$2"
    local ref=""

    if command -v gh >/dev/null 2>&1; then
        ref="$(gh release view -R "$repo_slug" --json tagName -q '.tagName' 2>/dev/null || true)"
        [ -z "$ref" ] && ref="$(gh api "repos/${repo_slug}/releases" --jq '.[0].tag_name // empty' 2>/dev/null || true)"
        [ -z "$ref" ] && ref="$(gh api "repos/${repo_slug}" --jq '.default_branch // empty' 2>/dev/null || true)"
    fi

    if [ -z "$ref" ] && command -v curl >/dev/null 2>&1; then
        local -a auth=()
        while IFS= read -r -d '' item; do auth+=("$item"); done < <(gh_auth_header)
        ref="$(curl -fsSL "${auth[@]}" "https://api.github.com/repos/${repo_slug}/releases/latest" 2>/dev/null \
            | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        [ -z "$ref" ] && ref="$(curl -fsSL "${auth[@]}" "https://api.github.com/repos/${repo_slug}/releases?per_page=1" 2>/dev/null \
            | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        [ -z "$ref" ] && ref="$(curl -fsSL "${auth[@]}" "https://api.github.com/repos/${repo_slug}" 2>/dev/null \
            | sed -n 's/.*"default_branch"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
    fi

    echo "${ref:-$fallback}"
}

resolve_latest_susfs_ref() {
    local fallback="gki-android15-6.6"
    local encoded_path
    encoded_path="$(printf '%s' "$SUSFS_PROJECT_PATH" | sed 's|/|%2F|g')"

    if [[ "$SUSFS_URL" == *"gitlab.com"* ]] && command -v curl >/dev/null 2>&1; then
        local branches_json branch
        branches_json="$(curl -fsSL "https://gitlab.com/api/v4/projects/${encoded_path}/repository/branches?per_page=100" 2>/dev/null || true)"
        if [ -n "$branches_json" ] && command -v python3 >/dev/null 2>&1; then
            branch="$(python3 - "$branches_json" <<'PY'
import json, re, sys
try:
    data = json.loads(sys.argv[1])
except Exception:
    sys.exit(0)
names = [b.get("name", "") for b in data if isinstance(b, dict)]
preferred = [n for n in names if re.search(r"gki-android15-6\.6|android15-6\.6", n)]
if preferred:
    preferred.sort(key=lambda s: (0 if s == "gki-android15-6.6" else 1, s))
    print(preferred[-1])
PY
)"
            [ -n "$branch" ] && { echo "$branch"; return; }
        fi
    fi

    if git ls-remote --heads "$SUSFS_URL" "refs/heads/*6.6*" 2>/dev/null | grep -q .; then
        branch="$(git ls-remote --heads "$SUSFS_URL" "refs/heads/*6.6*" \
            | awk '{print $2}' | sed 's#refs/heads/##' | sort | tail -n 1 || true)"
        [ -n "$branch" ] && { echo "$branch"; return; }
    fi

    echo "$fallback"
}

clone_ref() {
    local url="$1"
    local ref="$2"
    local dest="$3"

    rm -rf "$dest"
    if ! git clone --depth=1 --branch "$ref" "$url" "$dest" 2>/dev/null; then
        git clone "$url" "$dest"
        git -C "$dest" checkout "$ref"
    fi
}

find_susfs_patch() {
    local susfs_dir="$1"
    local candidates=(
        "$susfs_dir/kernel_patches/50_add_susfs_in_gki-android15-6.6.patch"
        "$susfs_dir/kernel_patches/50_add_susfs_in_gki-android15-6.6.diff"
    )
    local p
    for p in "${candidates[@]}"; do
        [ -f "$p" ] && { echo "$p"; return; }
    done
    find "$susfs_dir/kernel_patches" -maxdepth 2 -type f \( -name '*android15*6.6*.patch' -o -name '*6.6*.patch' \) | head -n 1 || true
}

apply_compat_fuse_stub() {
    local path_hide_c="$KERNEL_DIR/drivers/kernelsu/feature/path_hide.c"

    [ "$ROOT_IMPL" = "finasu" ] || return 0
    [ -f "$path_hide_c" ] || return 0

    python3 - "$path_hide_c" <<'PY'
import pathlib, re, sys

p = pathlib.Path(sys.argv[1])
src = p.read_text(encoding="utf-8")
orig = src

# إزالة أي تصريح extern للرمز المفقود لتفادي تعارض الربط
src = re.sub(
    r'^\s*(?:extern\s+)?[a-zA-Z0-9_\s\*]+?\bsusfs_is_fuse_dirent_sus_path\s*\([^;]*\)\s*;\s*\n',
    '',
    src,
    flags=re.M,
)

# تهيئة bool hidden افتراضياً لتفادي -Werror,-Wsometimes-uninitialized
src = re.sub(r'(\bbool\s+hidden)\s*;', r'\1 = false;', src)

# إضافة تعريف weak احتياطي للرابط فقط إذا لم يوجد تعريف آخر
if "susfs_is_fuse_dirent_sus_path" in src and "__attribute__((weak))" not in src:
    stub = """
#ifndef KSU_SUSFS_FUSE_DIRENT_WEAK_STUB
#define KSU_SUSFS_FUSE_DIRENT_WEAK_STUB
__attribute__((weak)) bool susfs_is_fuse_dirent_sus_path(void) { return false; }
#endif
"""
    m = list(re.finditer(r'^#include\b.*$', src, flags=re.M))
    pos = m[-1].end() if m else 0
    src = src[:pos] + "\n" + stub + src[pos:]

if src != orig:
    p.write_text(src, encoding="utf-8")
    print(f"Applied compatibility FUSE stub + hidden init in {p}")
PY

    rm -f "$OUT_DIR/drivers/kernelsu/feature/path_hide.o" \
          "$OUT_DIR/drivers/kernelsu/built-in.a" \
          "$OUT_DIR/drivers/built-in.a" \
          "$OUT_DIR/built-in.a" \
          "$OUT_DIR/vmlinux.a" \
          "$OUT_DIR/vmlinux.o" \
          "$OUT_DIR/.tmp_vmlinux.btf" \
          "$OUT_DIR/.btf.vmlinux.bin.o" 2>/dev/null || true
}

apply_force_module_version() {
    local mod_c="$KERNEL_DIR/kernel/module.c"
    [ -f "$mod_c" ] || return 0
    grep -q "but ignore" "$mod_c" && return 0

    python3 - "$mod_c" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
src = p.read_text(encoding="utf-8")
old_block = '\t\tpr_warn("%s: disagrees about version of symbol %s\\n",\n\t\t\t info->name, symname);\n\t\treturn 0;'
new_block = '\t\tpr_warn("%s: disagrees about version of symbol %s, but ignore...\\n",\n\t\t\t info->name, symname);'
if old_block in src:
    p.write_text(src.replace(old_block, new_block, 1), encoding="utf-8")
PY
}

echo "=== [1/6] Applying lake/pond base patches ==="
python3 "$KERNEL_DIR/lake_patches/apply_patches.py" "$KERNEL_DIR"
rm -f "$KERNEL_DIR/android/abi_gki_protected_exports_aarch64"

if [ "$APPLY_FORCE_MODULE_VERSION" = "1" ]; then
    apply_force_module_version
fi

ROOT_REQUESTED_REF="$ROOT_REF"
if [ -z "$ROOT_REF" ] || [ "$ROOT_REF" = "latest" ] || [ "$ROOT_REF" = "auto" ]; then
    ROOT_REF="$(resolve_latest_github_ref "$ROOT_REPO_SLUG" "$ROOT_FALLBACK_REF")"
fi

echo "=== [2/6] Setting up ${ROOT_IMPL} (${ROOT_REF}) ==="
ROOT_SRC_DIR="$KERNEL_DIR/RootImpl"
rm -rf "$KERNEL_DIR/FinaSU" "$ROOT_SRC_DIR"
clone_ref "$ROOT_URL" "$ROOT_REF" "$ROOT_SRC_DIR"
ROOT_COMMIT="$(git -C "$ROOT_SRC_DIR" rev-parse HEAD)"

[ -f "$ROOT_SRC_DIR/kernel/setup.sh" ] || { echo "ERROR: Missing $ROOT_SRC_DIR/kernel/setup.sh" >&2; exit 1; }
sh "$ROOT_SRC_DIR/kernel/setup.sh" --dir "$ROOT_SRC_DIR"

SUSFS_REQUESTED_REF="$SUSFS_REF"
if [ -z "$SUSFS_REF" ] || [ "$SUSFS_REF" = "latest" ] || [ "$SUSFS_REF" = "auto" ]; then
    SUSFS_REF="$(resolve_latest_susfs_ref)"
fi

echo "=== [3/6] Applying SUSFS (${SUSFS_REF}) ==="
SUSFS_DIR="$EXT_DIR/susfs4ksu"
clone_ref "$SUSFS_URL" "$SUSFS_REF" "$SUSFS_DIR"
SUSFS_COMMIT="$(git -C "$SUSFS_DIR" rev-parse HEAD)"

SUSFS_PATCH="$(find_susfs_patch "$SUSFS_DIR")"
[ -n "$SUSFS_PATCH" ] && [ -f "$SUSFS_PATCH" ] || { echo "ERROR: Missing SUSFS patch for 6.6" >&2; exit 1; }

patch -p1 --batch --forward < "$SUSFS_PATCH"
cp -a "$SUSFS_DIR/kernel_patches/fs/." "$KERNEL_DIR/fs/"
cp -a "$SUSFS_DIR/kernel_patches/include/linux/." "$KERNEL_DIR/include/linux/"

SUSFS_VERSION="$(grep -E '^#define SUSFS_VERSION' "$KERNEL_DIR/include/linux/susfs.h" | awk '{print $3}' | tr -d '"')"
echo "SUSFS version: $SUSFS_VERSION"

PATH_HIDE_C="$KERNEL_DIR/drivers/kernelsu/feature/path_hide.c"
if [ "$ROOT_IMPL" = "finasu" ] && [ -f "$PATH_HIDE_C" ] && grep -qw "susfs_is_fuse_dirent_sus_path" "$PATH_HIDE_C"; then
    if ! grep -rq "susfs_is_fuse_dirent_sus_path" "$KERNEL_DIR/fs/" "$KERNEL_DIR/include/linux/"; then
        if [ "$ALLOW_MISSING_FUSE_SUSFS_HOOK" = "1" ]; then
            echo "::warning::Applying compatibility FUSE stub for FinaSU build test."
            apply_compat_fuse_stub
        else
            echo "ERROR: Missing susfs_is_fuse_dirent_sus_path for FinaSU." >&2
            exit 1
        fi
    fi
fi

if [ "$APPLY_WILDKERNELS_UNICODE_FIX" = "1" ] || [ "$APPLY_WILDKERNELS_HIDE_ADB" = "1" ]; then
    WK_DIR="$EXT_DIR/wildkernels_patches"
    [ "$WILDKERNELS_REF" = "latest" ] || [ "$WILDKERNELS_REF" = "auto" ] && WILDKERNELS_REF="$(resolve_latest_github_ref "$WILDKERNELS_REPO_SLUG" "main")"
    clone_ref "$WILDKERNELS_URL" "$WILDKERNELS_REF" "$WK_DIR"
    [ "$APPLY_WILDKERNELS_UNICODE_FIX" = "1" ] && patch -p1 --batch --forward < "$WK_DIR/common/unicode_bypass_fix_6.1+.patch"
    [ "$APPLY_WILDKERNELS_HIDE_ADB" = "1" ] && patch -p1 --batch --forward < "$WK_DIR/common/hide_adb_jdwp_sockets.patch"
fi

if [ "$APPLY_NOMOUNT" = "1" ]; then
    NM_DIR="$EXT_DIR/nomount"
    [ "$NOMOUNT_REF" = "latest" ] || [ "$NOMOUNT_REF" = "auto" ] && NOMOUNT_REF="$(resolve_latest_github_ref "$NOMOUNT_REPO_SLUG" "master")"
    clone_ref "$NOMOUNT_URL" "$NOMOUNT_REF" "$NM_DIR"
    if [ -f "$NM_DIR/kernel/setup.sh" ]; then
        (cd "$KERNEL_DIR" && sh "$NM_DIR/kernel/setup.sh") || true
    fi
fi

if [ "$APPLY_BASEBAND_GUARD" = "1" ]; then
    BB_DIR="$EXT_DIR/baseband_guard"
    [ "$BASEBAND_GUARD_REF" = "latest" ] || [ "$BASEBAND_GUARD_REF" = "auto" ] && BASEBAND_GUARD_REF="$(resolve_latest_github_ref "$BASEBAND_GUARD_REPO_SLUG" "main")"
    clone_ref "$BASEBAND_GUARD_URL" "$BASEBAND_GUARD_REF" "$BB_DIR"
    if [ -f "$BB_DIR/setup.sh" ]; then
        (cd "$KERNEL_DIR" && sh "$BB_DIR/setup.sh")
    elif [ -f "$BB_DIR/baseband_guard.c" ]; then
        mkdir -p "$KERNEL_DIR/security/baseband_guard"
        cp -a "$BB_DIR/." "$KERNEL_DIR/security/baseband_guard/"
    fi
fi

if [ "$FETCH_DROIDSPACES" = "1" ]; then
    DS_DIR="$EXT_DIR/droidspaces_oss"
    [ "$DROIDSPACES_REF" = "latest" ] || [ "$DROIDSPACES_REF" = "auto" ] && DROIDSPACES_REF="$(resolve_latest_github_ref "$DROIDSPACES_REPO_SLUG" "main")"
    clone_ref "$DROIDSPACES_URL" "$DROIDSPACES_REF" "$DS_DIR"
fi

if [ -f "$ROOT_SRC_DIR/kernel/tools/check_susfs_inline.sh" ]; then
    sh "$ROOT_SRC_DIR/kernel/tools/check_susfs_inline.sh" "$KERNEL_DIR"
fi

if [ -n "$CONFIG_PATH" ]; then
    "$KERNEL_DIR/scripts/config" --file "$CONFIG_PATH" \
        --enable KSU --enable KSU_SUSFS --disable KSU_HOOK_TRACEPOINT \
        --enable KSU_HOOK_SUSFS_INLINE --enable KSU_DYNAMIC_MANAGER \
        --enable KPROBES --enable KALLSYMS_ALL --disable LOCALVERSION_AUTO
fi

META_FILE="${META_FILE:-$EXT_DIR/versions.env}"
cat > "$META_FILE" <<EOF
ROOT_IMPL=$ROOT_IMPL
ROOT_REF=$ROOT_REF
ROOT_COMMIT=$ROOT_COMMIT
SUSFS_URL=$SUSFS_URL
SUSFS_REF=$SUSFS_REF
SUSFS_COMMIT=$SUSFS_COMMIT
SUSFS_VERSION=$SUSFS_VERSION
ALLOW_MISSING_FUSE_SUSFS_HOOK=$ALLOW_MISSING_FUSE_SUSFS_HOOK
OUT_DIR=$OUT_DIR
EOF
