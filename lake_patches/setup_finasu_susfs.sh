#!/usr/bin/env bash
set -euo pipefail

KERNEL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="${EXT_DIR:-$(dirname "$KERNEL_DIR")/_kernel_ext}"

FINASU_URL="${FINASU_URL:-https://github.com/LyraVoid/FinaSU.git}"
FINASU_REPO_SLUG="${FINASU_REPO_SLUG:-LyraVoid/FinaSU}"
FINASU_REF="${FINASU_REF:-latest}"

SUSFS_URL="${SUSFS_URL:-https://gitlab.com/simonpunk/susfs4ksu.git}"
SUSFS_PROJECT_PATH="${SUSFS_PROJECT_PATH:-simonpunk/susfs4ksu}"
SUSFS_REF="${SUSFS_REF:-latest}"

WILDKERNELS_URL="${WILDKERNELS_URL:-https://github.com/WildKernels/kernel_patches.git}"
WILDKERNELS_REF="${WILDKERNELS_REF:-main}"
APPLY_WILDKERNELS_UNICODE_FIX="${APPLY_WILDKERNELS_UNICODE_FIX:-1}"
APPLY_WILDKERNELS_HIDE_ADB="${APPLY_WILDKERNELS_HIDE_ADB:-0}"
CONFIG_PATH="${CONFIG_PATH:-}"

cd "$KERNEL_DIR"
mkdir -p "$EXT_DIR"

resolve_latest_github_tag() {
    local repo_slug="$1"
    local fallback="$2"
    local tag=""

    if command -v gh >/dev/null 2>&1; then
        tag="$(gh release view -R "$repo_slug" --json tagName -q '.tagName' 2>/dev/null || true)"
    fi

    if [ -z "$tag" ] && command -v curl >/dev/null 2>&1; then
        local auth_header=()
        if [ -n "${GH_TOKEN:-}" ]; then
            auth_header=(-H "Authorization: Bearer ${GH_TOKEN}")
        elif [ -n "${GITHUB_TOKEN:-}" ]; then
            auth_header=(-H "Authorization: Bearer ${GITHUB_TOKEN}")
        fi

        tag="$(curl -fsSL "${auth_header[@]}" \
            "https://api.github.com/repos/${repo_slug}/releases/latest" 2>/dev/null \
            | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"

        if [ -z "$tag" ]; then
            tag="$(curl -fsSL "${auth_header[@]}" \
                "https://api.github.com/repos/${repo_slug}/releases?per_page=1" 2>/dev/null \
                | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        fi
    fi

    echo "${tag:-$fallback}"
}

resolve_latest_susfs_ref() {
    local fallback="gki-android15-6.6"
    local encoded_path
    encoded_path="$(printf '%s' "$SUSFS_PROJECT_PATH" | sed 's|/|%2F|g')"

    if command -v curl >/dev/null 2>&1; then
        # Try newest release tag first, then gki-android15-6.6 branches
        local tag
        tag="$(curl -fsSL "https://gitlab.com/api/v4/projects/${encoded_path}/releases?per_page=1" 2>/dev/null \
            | sed -n 's/.*"tag_name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
        if [ -n "$tag" ]; then
            echo "$tag"
            return
        fi

        local branch
        branch="$(curl -fsSL "https://gitlab.com/api/v4/projects/${encoded_path}/repository/branches?search=android15-6.6" 2>/dev/null \
            | sed -n 's/.*"name"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | head -n 1 || true)"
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

echo "=== [1/6] Applying lake/pond base patches ==="
python3 "$KERNEL_DIR/lake_patches/apply_patches.py" "$KERNEL_DIR"

if [ -f "$KERNEL_DIR/android/abi_gki_protected_exports_aarch64" ]; then
    echo "Removing android/abi_gki_protected_exports_aarch64"
    rm -f "$KERNEL_DIR/android/abi_gki_protected_exports_aarch64"
fi

FINASU_REQUESTED_REF="$FINASU_REF"
if [ -z "$FINASU_REF" ] || [ "$FINASU_REF" = "latest" ] || [ "$FINASU_REF" = "auto" ]; then
    FINASU_REF="$(resolve_latest_github_tag "$FINASU_REPO_SLUG" "v2.2.1")"
fi

echo "=== [2/6] Setting up FinaSU (requested=${FINASU_REQUESTED_REF} -> resolved=${FINASU_REF}) ==="
FINASU_DIR="$KERNEL_DIR/FinaSU"
clone_ref "$FINASU_URL" "$FINASU_REF" "$FINASU_DIR"
FINASU_COMMIT="$(git -C "$FINASU_DIR" rev-parse HEAD)"
echo "FinaSU commit: $FINASU_COMMIT"
sh "$FINASU_DIR/kernel/setup.sh" --dir "$FINASU_DIR"

SUSFS_REQUESTED_REF="$SUSFS_REF"
if [ -z "$SUSFS_REF" ] || [ "$SUSFS_REF" = "latest" ] || [ "$SUSFS_REF" = "auto" ]; then
    SUSFS_REF="$(resolve_latest_susfs_ref)"
fi

echo "=== [3/6] Applying SUSFS (requested=${SUSFS_REQUESTED_REF} -> resolved=${SUSFS_REF}) ==="
SUSFS_DIR="$EXT_DIR/susfs4ksu"
clone_ref "$SUSFS_URL" "$SUSFS_REF" "$SUSFS_DIR"
SUSFS_COMMIT="$(git -C "$SUSFS_DIR" rev-parse HEAD)"
echo "SUSFS commit: $SUSFS_COMMIT"

SUSFS_PATCH="$(find_susfs_patch "$SUSFS_DIR")"
[ -n "$SUSFS_PATCH" ] && [ -f "$SUSFS_PATCH" ] || { echo "ERROR: Missing SUSFS patch for 6.6 in $SUSFS_DIR/kernel_patches" >&2; exit 1; }
echo "Using SUSFS patch: $SUSFS_PATCH"

patch -p1 --batch --forward < "$SUSFS_PATCH"
cp -a "$SUSFS_DIR/kernel_patches/fs/." "$KERNEL_DIR/fs/"
cp -a "$SUSFS_DIR/kernel_patches/include/linux/." "$KERNEL_DIR/include/linux/"

SUSFS_VERSION="$(grep -E '^#define SUSFS_VERSION' "$KERNEL_DIR/include/linux/susfs.h" | awk '{print $3}' | tr -d '"')"
echo "SUSFS version: $SUSFS_VERSION"

PATH_HIDE_C="$KERNEL_DIR/drivers/kernelsu/feature/path_hide.c"
if [ -f "$PATH_HIDE_C" ] && grep -qw "susfs_is_fuse_dirent_sus_path" "$PATH_HIDE_C"; then
    if ! grep -rq "susfs_is_fuse_dirent_sus_path" "$KERNEL_DIR/fs/" "$KERNEL_DIR/include/linux/"; then
        echo "ERROR: susfs_is_fuse_dirent_sus_path is required by FinaSU (${FINASU_REF}) but missing from SUSFS (${SUSFS_REF})." >&2
        exit 1
    fi
fi

echo "=== [4/6] Optional WildKernels kernel_patches (${WILDKERNELS_REF}) ==="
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

echo "=== [5/6] Verifying FinaSU SUSFS Inline entry points ==="
sh "$FINASU_DIR/kernel/tools/check_susfs_inline.sh" "$KERNEL_DIR"

if [ -n "$CONFIG_PATH" ]; then
    echo "=== [6/6] Enabling FinaSU + SUSFS options in $CONFIG_PATH ==="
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
FINASU_REF=$FINASU_REF
FINASU_COMMIT=$FINASU_COMMIT
SUSFS_REF=$SUSFS_REF
SUSFS_COMMIT=$SUSFS_COMMIT
SUSFS_VERSION=$SUSFS_VERSION
WILDKERNELS_REF=$WILDKERNELS_REF
WILDKERNELS_COMMIT=$WILDKERNELS_COMMIT
APPLY_WILDKERNELS_UNICODE_FIX=$APPLY_WILDKERNELS_UNICODE_FIX
APPLY_WILDKERNELS_HIDE_ADB=$APPLY_WILDKERNELS_HIDE_ADB
EOF
echo "Wrote metadata to $META_FILE"
