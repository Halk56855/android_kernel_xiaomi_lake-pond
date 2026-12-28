#!/usr/bin/env bash
set -euo pipefail

KERNEL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="${EXT_DIR:-$(dirname "$KERNEL_DIR")/_kernel_ext}"

ROOT_IMPL="${ROOT_IMPL:-finasu}"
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
ALLOW_MISSING_FUSE_SUSFS_HOOK="${ALLOW_MISSING_FUSE_SUSFS_HOOK:-1}"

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
        if [ -z "$ref" ]; then
            ref="$(gh api "repos/${repo_slug}/releases" --jq '.[0].tag_name // empty' 2>/dev/null || true)"
        fi
        if [ -z "$ref" ]; then
            ref="$(gh api "repos/${repo_slug}" --jq '.default_branch // empty' 2>/dev/null || true)"
        fi
    fi

    if [ -z "$ref" ] && command -v curl >/dev/null 2>&1; then
        local -a auth=()
        while IFS= read -r -d '' item; do
            auth+=("$item")
        done < <(gh_auth_header)

        ref="$(curl -fsSL "${auth[@]}" \
            "https://api.github.com/repos/${repo_slug}/releases/latest" 2>/dev/null \
            | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"

        if [ -z "$ref" ]; then
            ref="$(curl -fsSL "${auth[@]}" \
                "https://api.github.com/repos/${repo_slug}/releases?per_page=1" 2>/dev/null \
                | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        fi

        if [ -z "$ref" ]; then
            ref="$(curl -fsSL "${auth[@]}" \
                "https://api.github.com/repos/${repo_slug}" 2>/dev/null \
                | sed -n 's/.*"default_branch"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        fi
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
            if [ -n "$branch" ]; then
                echo "$branch"
                return
            fi
        fi
    fi

    if git ls-remote --heads "$SUSFS_URL" "refs/heads/*6.6*" 2>/dev/null | grep -q .; then
        branch="$(git ls-remote --heads "$SUSFS_URL" "refs/heads/*6.6*" \
            | awk '{print $2}' \
            | sed 's#refs/heads/##' \
            | sort \
            | tail -n 1 || true)"
        if [ -n "$branch" ]; then
            echo "$branch"
            return
        fi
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
        if [ -f "$p" ]; then
            echo "$p"
            return
        fi
    done

    find "$susfs_dir/kernel_patches" -maxdepth 2 -type f \( -name '*android15*6.6*.patch' -o -name '*6.6*.patch' \) | head -n 1 || true
}

patch_missing_fuse_susfs_hook() {
    local path_hide_c="$KERNEL_DIR/drivers/kernelsu/feature/path_hide.c"
    local susfs_h="$KERNEL_DIR/include/linux/susfs.h"

    [ -f "$path_hide_c" ] || return 0
    grep -qw "susfs_is_fuse_dirent_sus_path" "$path_hide_c" || return 0

    if [ -f "$susfs_h" ] && ! grep -qw "susfs_is_fuse_dirent_sus_path" "$susfs_h"; then
        python3 - "$path_hide_c" "$susfs_h" <<'PY'
import pathlib, re, sys

hide_path = pathlib.Path(sys.argv[1])
hdr_path = pathlib.Path(sys.argv[2])

hide_src = hide_path.read_text(encoding="utf-8")
hdr_src = hdr_path.read_text(encoding="utf-8")

# Inspect call sites to detect arity/style if possible
calls = re.findall(r"susfs_is_fuse_dirent_sus_path\s*\(([^)]*)\)", hide_src)
argc = 1
if calls:
    args = [a.strip() for a in calls[0].split(",") if a.strip()]
    argc = max(1, len(args))

if argc == 1:
    stub = """
#ifndef CONFIG_KSU_SUSFS_HAS_FUSE_DIRENT_HOOK
static inline bool susfs_is_fuse_dirent_sus_path(const void *arg0)
{
\t(void)arg0;
\treturn false;
}
#endif
"""
elif argc == 2:
    stub = """
#ifndef CONFIG_KSU_SUSFS_HAS_FUSE_DIRENT_HOOK
static inline bool susfs_is_fuse_dirent_sus_path(const void *arg0, size_t arg1)
{
\t(void)arg0;
\t(void)arg1;
\treturn false;
}
#endif
"""
else:
    stub = """
#ifndef CONFIG_KSU_SUSFS_HAS_FUSE_DIRENT_HOOK
static inline bool susfs_is_fuse_dirent_sus_path(const void *arg0, size_t arg1, unsigned int arg2)
{
\t(void)arg0;
\t(void)arg1;
\t(void)arg2;
\treturn false;
}
#endif
"""

guard = "#endif\n"
if "susfs_is_fuse_dirent_sus_path" not in hdr_src and guard in hdr_src:
    idx = hdr_src.rfind(guard)
    hdr_path.write_text(hdr_src[:idx] + stub + hdr_src[idx:], encoding="utf-8")
    print(f"Inserted FUSE SUSFS stub (argc={argc}) into {hdr_path}")
PY
    fi
}

apply_force_module_version() {
    local mod_c="$KERNEL_DIR/kernel/module.c"
    [ -f "$mod_c" ] || { echo "::warning::kernel/module.c not found; skipping force module version patch."; return 0; }

    if grep -q "but ignore" "$mod_c"; then
        echo "Force module version patch already present in kernel/module.c"
        return 0
    fi

    python3 - "$mod_c" <<'PY'
import pathlib, sys

p = pathlib.Path(sys.argv[1])
src = p.read_text(encoding="utf-8")

old_block = '''\t\tpr_warn("%s: disagrees about version of symbol %s\\n",
\t\t\t info->name, symname);
\t\treturn 0;'''

new_block = '''\t\tpr_warn("%s: disagrees about version of symbol %s, but ignore...\\n",
\t\t\t info->name, symname);'''

if old_block in src:
    p.write_text(src.replace(old_block, new_block, 1), encoding="utf-8")
    print("Applied force module version override to kernel/module.c")
else:
    print("::warning::Could not locate exact check_version block in kernel/module.c; skipped.")
PY
}

echo "=== [1/6] Applying lake/pond base patches ==="
python3 "$KERNEL_DIR/lake_patches/apply_patches.py" "$KERNEL_DIR"

if [ -f "$KERNEL_DIR/android/abi_gki_protected_exports_aarch64" ]; then
    echo "Removing android/abi_gki_protected_exports_aarch64"
    rm -f "$KERNEL_DIR/android/abi_gki_protected_exports_aarch64"
fi

if [ "$APPLY_FORCE_MODULE_VERSION" = "1" ]; then
    echo "=== [1b/6] Applying force module version (2476d26) ==="
    apply_force_module_version
fi

ROOT_REQUESTED_REF="$ROOT_REF"
if [ -z "$ROOT_REF" ] || [ "$ROOT_REF" = "latest" ] || [ "$ROOT_REF" = "auto" ]; then
    ROOT_REF="$(resolve_latest_github_ref "$ROOT_REPO_SLUG" "$ROOT_FALLBACK_REF")"
fi

echo "=== [2/6] Setting up ${ROOT_IMPL} (requested=${ROOT_REQUESTED_REF} -> resolved=${ROOT_REF}) ==="
ROOT_SRC_DIR="$KERNEL_DIR/RootImpl"
rm -rf "$KERNEL_DIR/FinaSU" "$ROOT_SRC_DIR"
clone_ref "$ROOT_URL" "$ROOT_REF" "$ROOT_SRC_DIR"
ROOT_COMMIT="$(git -C "$ROOT_SRC_DIR" rev-parse HEAD)"
echo "${ROOT_IMPL} commit: $ROOT_COMMIT"

if [ -f "$ROOT_SRC_DIR/kernel/setup.sh" ]; then
    sh "$ROOT_SRC_DIR/kernel/setup.sh" --dir "$ROOT_SRC_DIR"
else
    echo "ERROR: Missing $ROOT_SRC_DIR/kernel/setup.sh for ${ROOT_IMPL}" >&2
    exit 1
fi

SUSFS_REQUESTED_REF="$SUSFS_REF"
if [ -z "$SUSFS_REF" ] || [ "$SUSFS_REF" = "latest" ] || [ "$SUSFS_REF" = "auto" ]; then
    SUSFS_REF="$(resolve_latest_susfs_ref)"
fi

echo "=== [3/6] Applying SUSFS from ${SUSFS_URL} (requested=${SUSFS_REQUESTED_REF} -> resolved=${SUSFS_REF}) ==="
SUSFS_DIR="$EXT_DIR/susfs4ksu"
clone_ref "$SUSFS_URL" "$SUSFS_REF" "$SUSFS_DIR"
SUSFS_COMMIT="$(git -C "$SUSFS_DIR" rev-parse HEAD)"
echo "SUSFS commit: $SUSFS_COMMIT"

SUSFS_PATCH="$(find_susfs_patch "$SUSFS_DIR")"
if [ -z "$SUSFS_PATCH" ] && [ "$SUSFS_REF" != "gki-android15-6.6" ]; then
    echo "::warning::No 6.6 patch in SUSFS ref '${SUSFS_REF}', retrying with gki-android15-6.6"
    SUSFS_REF="gki-android15-6.6"
    clone_ref "$SUSFS_URL" "$SUSFS_REF" "$SUSFS_DIR"
    SUSFS_COMMIT="$(git -C "$SUSFS_DIR" rev-parse HEAD)"
    SUSFS_PATCH="$(find_susfs_patch "$SUSFS_DIR")"
fi
[ -n "$SUSFS_PATCH" ] && [ -f "$SUSFS_PATCH" ] || { echo "ERROR: Missing SUSFS patch for 6.6 in $SUSFS_DIR/kernel_patches" >&2; exit 1; }
echo "Using SUSFS patch: $SUSFS_PATCH"

patch -p1 --batch --forward < "$SUSFS_PATCH"
cp -a "$SUSFS_DIR/kernel_patches/fs/." "$KERNEL_DIR/fs/"
cp -a "$SUSFS_DIR/kernel_patches/include/linux/." "$KERNEL_DIR/include/linux/"

SUSFS_VERSION="$(grep -E '^#define SUSFS_VERSION' "$KERNEL_DIR/include/linux/susfs.h" | awk '{print $3}' | tr -d '"')"
echo "SUSFS version: $SUSFS_VERSION"

PATH_HIDE_C="$KERNEL_DIR/drivers/kernelsu/feature/path_hide.c"
if [ "$ROOT_IMPL" = "finasu" ] && [ -f "$PATH_HIDE_C" ] && grep -qw "susfs_is_fuse_dirent_sus_path" "$PATH_HIDE_C"; then
    if ! grep -rq "susfs_is_fuse_dirent_sus_path" "$KERNEL_DIR/fs/" "$KERNEL_DIR/include/linux/"; then
        if [ "$ALLOW_MISSING_FUSE_SUSFS_HOOK" = "1" ]; then
            echo "::warning::susfs_is_fuse_dirent_sus_path is missing in SUSFS (${SUSFS_REF}); inserting stub for build test."
            patch_missing_fuse_susfs_hook
        else
            echo "ERROR: susfs_is_fuse_dirent_sus_path is required by FinaSU (${ROOT_REF}) but missing from SUSFS (${SUSFS_REF})." >&2
            exit 1
        fi
    fi
fi

WILDKERNELS_REQUESTED_REF="$WILDKERNELS_REF"
if [ -z "$WILDKERNELS_REF" ] || [ "$WILDKERNELS_REF" = "latest" ] || [ "$WILDKERNELS_REF" = "auto" ]; then
    WILDKERNELS_REF="$(resolve_latest_github_ref "$WILDKERNELS_REPO_SLUG" "main")"
fi

echo "=== [4/6] Optional WildKernels kernel_patches (requested=${WILDKERNELS_REQUESTED_REF} -> resolved=${WILDKERNELS_REF}) ==="
WILDKERNELS_COMMIT="skipped"
if [ "$APPLY_WILDKERNELS_UNICODE_FIX" = "1" ] || [ "$APPLY_WILDKERNELS_HIDE_ADB" = "1" ]; then
    WK_DIR="$EXT_DIR/wildkernels_patches"
    clone_ref "$WILDKERNELS_URL" "$WILDKERNELS_REF" "$WK_DIR"
    WILDKERNELS_COMMIT="$(git -C "$WK_DIR" rev-parse HEAD)"
    echo "WildKernels kernel_patches commit: $WILDKERNELS_COMMIT"

    if [ "$APPLY_WILDKERNELS_UNICODE_FIX" = "1" ]; then
        PATCH_FILE="$WK_DIR/common/unicode_bypass_fix_6.1+.patch"
        echo "Applying $PATCH_FILE"
        patch -p1 --batch --forward < "$PATCH_FILE"
    fi

    if [ "$APPLY_WILDKERNELS_HIDE_ADB" = "1" ]; then
        PATCH_FILE="$WK_DIR/common/hide_adb_jdwp_sockets.patch"
        echo "Applying $PATCH_FILE"
        patch -p1 --batch --forward < "$PATCH_FILE"
    fi
fi

echo "=== [4b/6] Optional extra repos (NoMount, Baseband-guard, Droidspaces-OSS) ==="
NOMOUNT_COMMIT="skipped"
if [ "$APPLY_NOMOUNT" = "1" ]; then
    if [ -z "$NOMOUNT_REF" ] || [ "$NOMOUNT_REF" = "latest" ] || [ "$NOMOUNT_REF" = "auto" ]; then
        NOMOUNT_REF="$(resolve_latest_github_ref "$NOMOUNT_REPO_SLUG" "master")"
    fi
    NM_DIR="$EXT_DIR/nomount"
    clone_ref "$NOMOUNT_URL" "$NOMOUNT_REF" "$NM_DIR"
    NOMOUNT_COMMIT="$(git -C "$NM_DIR" rev-parse HEAD)"
    echo "NoMount commit: $NOMOUNT_COMMIT"
    if [ -f "$NM_DIR/kernel/setup.sh" ]; then
        if ! (cd "$KERNEL_DIR" && sh "$NM_DIR/kernel/setup.sh"); then
            echo "::warning::NoMount setup.sh returned non-zero (likely internal git checkout bug); falling back to direct copy if fs/nomount exists."
            if [ -d "$NM_DIR/kernel/fs/nomount" ]; then
                mkdir -p "$KERNEL_DIR/fs/nomount"
                cp -a "$NM_DIR/kernel/fs/nomount/." "$KERNEL_DIR/fs/nomount/"
            fi
        fi
    elif [ -d "$NM_DIR/patches" ]; then
        for p in "$NM_DIR/patches"/*.patch; do
            [ -f "$p" ] && patch -p1 --batch --forward < "$p"
        done
    fi
fi

BASEBAND_GUARD_COMMIT="skipped"
if [ "$APPLY_BASEBAND_GUARD" = "1" ]; then
    if [ -z "$BASEBAND_GUARD_REF" ] || [ "$BASEBAND_GUARD_REF" = "latest" ] || [ "$BASEBAND_GUARD_REF" = "auto" ]; then
        BASEBAND_GUARD_REF="$(resolve_latest_github_ref "$BASEBAND_GUARD_REPO_SLUG" "main")"
    fi
    BB_DIR="$EXT_DIR/baseband_guard"
    clone_ref "$BASEBAND_GUARD_URL" "$BASEBAND_GUARD_REF" "$BB_DIR"
    BASEBAND_GUARD_COMMIT="$(git -C "$BB_DIR" rev-parse HEAD)"
    echo "Baseband-guard commit: $BASEBAND_GUARD_COMMIT"
    if [ -f "$BB_DIR/setup.sh" ]; then
        (cd "$KERNEL_DIR" && sh "$BB_DIR/setup.sh")
    elif [ -f "$BB_DIR/baseband_guard.c" ]; then
        mkdir -p "$KERNEL_DIR/security/baseband_guard"
        cp -a "$BB_DIR/." "$KERNEL_DIR/security/baseband_guard/"
    else
        while IFS= read -r -d '' p; do
            patch -p1 --batch --forward < "$p"
        done < <(find "$BB_DIR" -maxdepth 3 -type f -name '*.patch' -print0 2>/dev/null || true)
    fi
fi

DROIDSPACES_COMMIT="skipped"
if [ "$FETCH_DROIDSPACES" = "1" ]; then
    if [ -z "$DROIDSPACES_REF" ] || [ "$DROIDSPACES_REF" = "latest" ] || [ "$DROIDSPACES_REF" = "auto" ]; then
        DROIDSPACES_REF="$(resolve_latest_github_ref "$DROIDSPACES_REPO_SLUG" "main")"
    fi
    DS_DIR="$EXT_DIR/droidspaces_oss"
    clone_ref "$DROIDSPACES_URL" "$DROIDSPACES_REF" "$DS_DIR"
    DROIDSPACES_COMMIT="$(git -C "$DS_DIR" rev-parse HEAD)"
    echo "Droidspaces-OSS commit: $DROIDSPACES_COMMIT"
fi

echo "=== [5/6] Verifying SUSFS Inline entry points ==="
if [ -f "$ROOT_SRC_DIR/kernel/tools/check_susfs_inline.sh" ]; then
    sh "$ROOT_SRC_DIR/kernel/tools/check_susfs_inline.sh" "$KERNEL_DIR"
fi

if [ -n "$CONFIG_PATH" ]; then
    echo "=== [6/6] Enabling KSU + SUSFS options in $CONFIG_PATH ==="
    "$KERNEL_DIR/scripts/config" --file "$CONFIG_PATH" \
        --enable KSU \
        --enable KSU_SUSFS \
        --disable KSU_HOOK_TRACEPOINT \
        --enable KSU_HOOK_SUSFS_INLINE \
        --enable KSU_DYNAMIC_MANAGER \
        --enable KSU_SUSFS_SUS_PATH \
        --enable KSU_SUSFS_SUS_MOUNT \
        --enable KSU_SUSFS_SUS_KSTAT \
        --enable KSU_SUSFS_SPOOF_UNAME \
        --enable KSU_SUSFS_ENABLE_LOG \
        --enable KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS \
        --enable KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG \
        --enable KSU_SUSFS_OPEN_REDIRECT \
        --enable KSU_SUSFS_SUS_MAP \
        --enable KSU_SUSFS_PRIORITY_UID_FILTER \
        --enable KPROBES \
        --enable KALLSYMS_ALL \
        --enable EXT4_FS \
        --enable OVERLAY_FS \
        --enable HEADERS_INSTALL \
        --disable LOCALVERSION_AUTO
fi

META_FILE="${META_FILE:-$EXT_DIR/versions.env}"
cat > "$META_FILE" <<EOF
ROOT_IMPL=$ROOT_IMPL
ROOT_URL=$ROOT_URL
ROOT_REF=$ROOT_REF
ROOT_COMMIT=$ROOT_COMMIT
SUSFS_URL=$SUSFS_URL
SUSFS_REF=$SUSFS_REF
SUSFS_COMMIT=$SUSFS_COMMIT
SUSFS_VERSION=$SUSFS_VERSION
ALLOW_MISSING_FUSE_SUSFS_HOOK=$ALLOW_MISSING_FUSE_SUSFS_HOOK
WILDKERNELS_REF=$WILDKERNELS_REF
WILDKERNELS_COMMIT=$WILDKERNELS_COMMIT
APPLY_WILDKERNELS_UNICODE_FIX=$APPLY_WILDKERNELS_UNICODE_FIX
APPLY_WILDKERNELS_HIDE_ADB=$APPLY_WILDKERNELS_HIDE_ADB
NOMOUNT_REF=$NOMOUNT_REF
NOMOUNT_COMMIT=$NOMOUNT_COMMIT
BASEBAND_GUARD_REF=$BASEBAND_GUARD_REF
BASEBAND_GUARD_COMMIT=$BASEBAND_GUARD_COMMIT
DROIDSPACES_REF=$DROIDSPACES_REF
DROIDSPACES_COMMIT=$DROIDSPACES_COMMIT
APPLY_FORCE_MODULE_VERSION=$APPLY_FORCE_MODULE_VERSION
EOF
echo "Wrote metadata to $META_FILE"
