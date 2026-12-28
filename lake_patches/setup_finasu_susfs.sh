#!/usr/bin/env bash
set -euo pipefail

KERNEL_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
EXT_DIR="${EXT_DIR:-$(dirname "$KERNEL_DIR")/_kernel_ext}"

# ------------------------------------------------------------------------------
# Root implementation selection & verified pins (aligned with WildKernels GKI 6.6)
# ------------------------------------------------------------------------------
ROOT_IMPL="${ROOT_IMPL:-finasu}"
ROOT_REF="${ROOT_REF:-${FINASU_REF:-verified}}"
ROOT_URL="${ROOT_URL:-${FINASU_URL:-}}"
ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-${FINASU_REPO_SLUG:-}}"
ROOT_BRANCH="${ROOT_BRANCH:-}"
USE_SUSFS="${USE_SUSFS:-1}"

case "$ROOT_IMPL" in
    finasu)
        ROOT_URL="${ROOT_URL:-https://github.com/LyraVoid/FinaSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-LyraVoid/FinaSU}"
        ROOT_DIR_NAME="FinaSU"
        ROOT_BRANCH="${ROOT_BRANCH:-master}"
        ROOT_VERIFIED_PIN="19ab34b16668c09dc62a544b1d6f500712c61807"
        ;;
    kernelsu)
        ROOT_URL="${ROOT_URL:-https://github.com/tiann/KernelSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-tiann/KernelSU}"
        ROOT_DIR_NAME="KernelSU"
        ROOT_BRANCH="${ROOT_BRANCH:-main}"
        ROOT_VERIFIED_PIN="a142d89611cdc1accbb633da050fee30673f4a2b"
        ;;
    kernelsu-next)
        # pershoot/KernelSU-Next dev-susfs carries native SUSFS integration.
        ROOT_URL="${ROOT_URL:-https://github.com/pershoot/KernelSU-Next.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-pershoot/KernelSU-Next}"
        ROOT_DIR_NAME="KernelSU-Next"
        ROOT_BRANCH="${ROOT_BRANCH:-dev-susfs}"
        ROOT_VERIFIED_PIN=""
        ;;
    bakasu)
        ROOT_URL="${ROOT_URL:-https://github.com/Baka-SU/BakaSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-Baka-SU/BakaSU}"
        ROOT_DIR_NAME="BakaSU"
        ROOT_BRANCH="${ROOT_BRANCH:-main}"
        ROOT_VERIFIED_PIN="4ccbfff022d30158990098e915066f10dc273534"
        ;;
    suki-su-ultra)
        ROOT_URL="${ROOT_URL:-https://github.com/SukiSU-Ultra/SukiSU-Ultra.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-SukiSU-Ultra/SukiSU-Ultra}"
        ROOT_DIR_NAME="SukiSU-Ultra"
        if [ "$USE_SUSFS" = "1" ]; then
            ROOT_BRANCH="${ROOT_BRANCH:-builtin}"
            ROOT_VERIFIED_PIN="4bec532dd447e2852aa8932afa768255350c103a"
        else
            ROOT_BRANCH="${ROOT_BRANCH:-main}"
            ROOT_VERIFIED_PIN=""
        fi
        ;;
    kowsu)
        ROOT_URL="${ROOT_URL:-https://github.com/KOWX712/KernelSU.git}"
        ROOT_REPO_SLUG="${ROOT_REPO_SLUG:-KOWX712/KernelSU}"
        ROOT_DIR_NAME="KowSU"
        ROOT_BRANCH="${ROOT_BRANCH:-master}"
        ROOT_VERIFIED_PIN=""
        # Upstream KowSU has no SUSFS support.
        USE_SUSFS="0"
        ;;
    *)
        echo "ERROR: Unsupported ROOT_IMPL='$ROOT_IMPL'" >&2
        exit 1
        ;;
esac

# ------------------------------------------------------------------------------
# Feature toggles
# ------------------------------------------------------------------------------
SUSFS_URL="${SUSFS_URL:-https://gitlab.com/simonpunk/susfs4ksu.git}"
SUSFS_BRANCH="${SUSFS_BRANCH:-gki-android15-6.6}"
SUSFS_VERIFIED_PIN="5391c3b97e52e2b3554893cec6ee57f9f921dd61"
SUSFS_REF="${SUSFS_REF:-verified}"

WILDKERNELS_URL="${WILDKERNELS_URL:-https://github.com/WildKernels/kernel_patches.git}"
WILDKERNELS_REF="${WILDKERNELS_REF:-main}"
APPLY_WILDKERNELS_UNICODE_FIX="${APPLY_WILDKERNELS_UNICODE_FIX:-1}"
APPLY_WILDKERNELS_PTRACE_FIX="${APPLY_WILDKERNELS_PTRACE_FIX:-1}"
APPLY_WILDKERNELS_HIDE_ADB="${APPLY_WILDKERNELS_HIDE_ADB:-0}"
APPLY_BBRV3="${APPLY_BBRV3:-1}"
APPLY_NTSYNC="${APPLY_NTSYNC:-1}"
APPLY_PERF="${APPLY_PERF:-1}"

APPLY_BASEBAND_GUARD="${APPLY_BASEBAND_GUARD:-1}"
BASEBAND_GUARD_URL="${BASEBAND_GUARD_URL:-https://github.com/vc-teahouse/Baseband-guard.git}"
BASEBAND_GUARD_REF="${BASEBAND_GUARD_REF:-main}"

APPLY_DROIDSPACES="${APPLY_DROIDSPACES:-1}"
DROIDSPACES_URL="${DROIDSPACES_URL:-https://github.com/ravindu644/Droidspaces-OSS.git}"
DROIDSPACES_REF="${DROIDSPACES_REF:-main}"

APPLY_NOMOUNT_INKERNEL="${APPLY_NOMOUNT_INKERNEL:-0}"
NOMOUNT_URL="${NOMOUNT_URL:-https://github.com/maxsteeel/nomount.git}"
NOMOUNT_REF="${NOMOUNT_REF:-dev}"

APPLY_FORCE_MODULE_VERSION="${APPLY_FORCE_MODULE_VERSION:-0}"
ALLOW_MISSING_FUSE_SUSFS_HOOK="${ALLOW_MISSING_FUSE_SUSFS_HOOK:-1}"
OUT_DIR="${OUT_DIR:-}"

cd "$KERNEL_DIR"
mkdir -p "$EXT_DIR"

retry() {
    local n=0
    until [ "$n" -ge 5 ]; do
        "$@" && return 0
        n=$((n + 1))
        echo "retry $n/5 failed for: $*" >&2
        sleep 5
    done
    return 1
}

is_sha() {
    [[ "${1:-}" =~ ^[0-9a-f]{40}$ ]]
}

clone_checkout() {
    local url="$1"
    local ref="$2"
    local dest="$3"
    local fallback_branch="${4:-}"

    rm -rf "$dest"
    if is_sha "$ref"; then
        retry git clone --no-checkout "$url" "$dest"
        retry git -C "$dest" fetch --depth=1 origin "$ref"
        git -C "$dest" checkout --detach "$ref"
    elif [ -n "$ref" ] && [ "$ref" != "latest" ] && [ "$ref" != "auto" ] && [ "$ref" != "verified" ]; then
        if ! git clone --depth=1 --branch "$ref" "$url" "$dest" 2>/dev/null; then
            rm -rf "$dest"
            retry git clone "$url" "$dest"
            git -C "$dest" checkout --detach "$ref"
        fi
    elif [ -n "$fallback_branch" ]; then
        retry git clone --depth=1 --branch "$fallback_branch" "$url" "$dest"
    else
        retry git clone --depth=1 "$url" "$dest"
    fi
}

check_no_rejects() {
    local dir="$1"
    local label="$2"
    local rej
    rej="$(find "$dir" -maxdepth 6 -name '*.rej' -print 2>/dev/null || true)"
    if [ -n "$rej" ]; then
        echo "ERROR: $label left patch rejects:" >&2
        echo "$rej" >&2
        exit 1
    fi
}

apply_force_module_version() {
    local mod_c="$KERNEL_DIR/kernel/module/main.c"
    [ -f "$mod_c" ] || mod_c="$KERNEL_DIR/kernel/module.c"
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
    print(f"Patched force module version in {p}")
PY
}

# ------------------------------------------------------------------------------
# [1/8] Lake/Pond base patches & protected exports
# ------------------------------------------------------------------------------
echo "=== [1/8] Applying lake/pond base patches ==="
python3 "$KERNEL_DIR/lake_patches/apply_patches.py" "$KERNEL_DIR"
rm -f "$KERNEL_DIR/android/abi_gki_protected_exports_aarch64"

if [ "$APPLY_FORCE_MODULE_VERSION" = "1" ]; then
    apply_force_module_version
fi

# ------------------------------------------------------------------------------
# [2/8] Root implementation checkout & symlink (preserves ../../uapi & git info)
# ------------------------------------------------------------------------------
EFFECTIVE_ROOT_REF="$ROOT_REF"
if [ -z "$EFFECTIVE_ROOT_REF" ] || [ "$EFFECTIVE_ROOT_REF" = "verified" ]; then
    if [ -n "$ROOT_VERIFIED_PIN" ]; then
        EFFECTIVE_ROOT_REF="$ROOT_VERIFIED_PIN"
    else
        EFFECTIVE_ROOT_REF="$ROOT_BRANCH"
    fi
elif [ "$EFFECTIVE_ROOT_REF" = "latest" ] || [ "$EFFECTIVE_ROOT_REF" = "auto" ]; then
    EFFECTIVE_ROOT_REF="$ROOT_BRANCH"
fi

echo "=== [2/8] Setting up ${ROOT_IMPL} (${ROOT_REPO_SLUG} @ ${EFFECTIVE_ROOT_REF}) ==="
for candidate in KernelSU KernelSU-Next BakaSU FinaSU SukiSU-Ultra KowSU RootImpl; do
    rm -rf "$KERNEL_DIR/$candidate"
done
rm -rf "$KERNEL_DIR/drivers/kernelsu"

ROOT_SRC_DIR="$KERNEL_DIR/$ROOT_DIR_NAME"
clone_checkout "$ROOT_URL" "$EFFECTIVE_ROOT_REF" "$ROOT_SRC_DIR" "$ROOT_BRANCH"
ROOT_COMMIT="$(git -C "$ROOT_SRC_DIR" rev-parse HEAD)"
ROOT_SHORT="${ROOT_COMMIT:0:12}"

# Pin deterministic KSU_VERSION when Kbuild uses the BASE_BRANCH git heuristic
if [ -f "$ROOT_SRC_DIR/kernel/Kbuild" ] && grep -q 'BASE_BRANCH' "$ROOT_SRC_DIR/kernel/Kbuild" && ! grep -q '^# CI: deterministic KSU_VERSION' "$ROOT_SRC_DIR/kernel/Kbuild"; then
    if [ -f "$ROOT_SRC_DIR/.git/shallow" ]; then
        git -C "$ROOT_SRC_DIR" fetch --unshallow --tags origin 2>/dev/null || true
    fi
    BASE_COMMIT="$(git -C "$ROOT_SRC_DIR" merge-base HEAD "refs/remotes/origin/${ROOT_BRANCH}" 2>/dev/null || echo "$ROOT_COMMIT")"
    KSU_COUNT="$(git -C "$ROOT_SRC_DIR" rev-list --count "$BASE_COMMIT" 2>/dev/null || echo "0")"
    KSU_TAG="$(git -C "$ROOT_SRC_DIR" describe --tags --abbrev=0 "$BASE_COMMIT" 2>/dev/null || echo "unknown")"
    KSU_VER=$((30000 + KSU_COUNT))
    {
        echo ''
        echo '# CI: deterministic KSU_VERSION (added by setup_finasu_susfs.sh).'
        echo "KSU_VERSION := $KSU_VER"
        echo "KSU_VERSION_TAG := \"$KSU_TAG\""
    } >> "$ROOT_SRC_DIR/kernel/Kbuild"
    echo "[+] Pinned KSU_VERSION=${KSU_VER} (tag=${KSU_TAG})"
fi

# Soften known upstream Kbuild guards
if [ "$ROOT_IMPL" = "kernelsu-next" ] && [ -f "$ROOT_SRC_DIR/kernel/Kbuild" ]; then
    sed -i 's/$(error "KernelSU requires either CONFIG_KPROBES=y or CONFIG_KSU_SUSFS=y")/$(warning "KernelSU requires either CONFIG_KPROBES=y or CONFIG_KSU_SUSFS=y")/' "$ROOT_SRC_DIR/kernel/Kbuild" || true
fi
if [ "$ROOT_IMPL" = "bakasu" ] && [ -f "$ROOT_SRC_DIR/kernel/Kbuild" ]; then
    sed -i 's/\$(error You should use \$(REPO_NAME) as a git submodule instead of copying code directly)/\$(warning You should use \$(REPO_NAME) as a git submodule instead of copying code directly)/' "$ROOT_SRC_DIR/kernel/Kbuild" || true
fi

[ -f "$ROOT_SRC_DIR/kernel/Kconfig" ] || { echo "ERROR: Missing $ROOT_SRC_DIR/kernel/Kconfig" >&2; exit 1; }
[ -f "$ROOT_SRC_DIR/kernel/Makefile" ] || [ -f "$ROOT_SRC_DIR/kernel/Kbuild" ] || { echo "ERROR: Missing kernel Makefile/Kbuild under $ROOT_SRC_DIR/kernel" >&2; exit 1; }

# Symlink (NOT copy) so relative paths like FinaSU's kernel/include/uapi -> ../../uapi stay valid
ln -sfn "../$ROOT_DIR_NAME/kernel" "$KERNEL_DIR/drivers/kernelsu"
grep -q 'obj-$(CONFIG_KSU) += kernelsu/' "$KERNEL_DIR/drivers/Makefile" || \
    printf '\nobj-$(CONFIG_KSU) += kernelsu/\n' >> "$KERNEL_DIR/drivers/Makefile"
grep -q 'source "drivers/kernelsu/Kconfig"' "$KERNEL_DIR/drivers/Kconfig" || \
    sed -i '/endmenu/i source "drivers/kernelsu/Kconfig"' "$KERNEL_DIR/drivers/Kconfig"

echo "[+] Symlinked drivers/kernelsu -> ../$ROOT_DIR_NAME/kernel ($ROOT_SHORT)"

# ------------------------------------------------------------------------------
# [3/8] SUSFS (simonpunk/susfs4ksu gki-android15-6.6)
# ------------------------------------------------------------------------------
SUSFS_COMMIT="disabled"
SUSFS_VERSION="disabled"
EFFECTIVE_SUSFS_REF="disabled"

if [ "$USE_SUSFS" = "1" ]; then
    EFFECTIVE_SUSFS_REF="$SUSFS_REF"
    if [ -z "$EFFECTIVE_SUSFS_REF" ] || [ "$EFFECTIVE_SUSFS_REF" = "verified" ]; then
        EFFECTIVE_SUSFS_REF="$SUSFS_VERIFIED_PIN"
    elif [ "$EFFECTIVE_SUSFS_REF" = "latest" ] || [ "$EFFECTIVE_SUSFS_REF" = "auto" ]; then
        EFFECTIVE_SUSFS_REF="$SUSFS_BRANCH"
    fi

    echo "=== [3/8] Applying SUSFS (${SUSFS_BRANCH} @ ${EFFECTIVE_SUSFS_REF}) ==="
    SUSFS_DIR="$EXT_DIR/susfs4ksu"
    clone_checkout "$SUSFS_URL" "$EFFECTIVE_SUSFS_REF" "$SUSFS_DIR" "$SUSFS_BRANCH"

    # For KernelSU-Next (pershoot/dev-susfs), apply pershoot's 3 verified fs/susfs.c fixes
    if [ "$ROOT_IMPL" = "kernelsu-next" ]; then
        echo "[+] Applying pershoot SUSFS compatibility cherry-picks for KernelSU-Next"
        retry git -C "$SUSFS_DIR" fetch https://gitlab.com/pershoot/susfs4ksu.git \
            c295ff24c3108934d1ed800510d62a8724ee2925 \
            08cbf196246bfec6844beaaf89073a5b49df2895 \
            2e6b9936e3ab100c21b76f708f1076f95112836e
        git -C "$SUSFS_DIR" -c user.name="CI" -c user.email="ci@local" cherry-pick --no-commit \
            c295ff24c3108934d1ed800510d62a8724ee2925 \
            08cbf196246bfec6844beaaf89073a5b49df2895 \
            2e6b9936e3ab100c21b76f708f1076f95112836e
    fi

    SUSFS_COMMIT="$(git -C "$SUSFS_DIR" rev-parse HEAD)"

    # Only tiann/KernelSU main needs 10_enable_susfs_for_ksu.patch; all other SUSFS-capable forks include it natively
    if [ "$ROOT_IMPL" = "kernelsu" ]; then
        KSU_SUSFS_PATCH="$SUSFS_DIR/kernel_patches/KernelSU/10_enable_susfs_for_ksu.patch"
        [ -f "$KSU_SUSFS_PATCH" ] || { echo "ERROR: Missing $KSU_SUSFS_PATCH" >&2; exit 1; }
        echo "[+] Applying 10_enable_susfs_for_ksu.patch to KernelSU"
        (cd "$ROOT_SRC_DIR" && patch -p1 --batch --forward < "$KSU_SUSFS_PATCH")
        check_no_rejects "$ROOT_SRC_DIR" "10_enable_susfs_for_ksu.patch"
    fi

    # Copy SUSFS kernel files & apply 50_add patch cleanly
    cp -a "$SUSFS_DIR/kernel_patches/fs/." "$KERNEL_DIR/fs/"
    cp -a "$SUSFS_DIR/kernel_patches/include/linux/." "$KERNEL_DIR/include/linux/"

    SUSFS_PATCH="$SUSFS_DIR/kernel_patches/50_add_susfs_in_gki-android15-6.6.patch"
    [ -f "$SUSFS_PATCH" ] || { echo "ERROR: Missing $SUSFS_PATCH" >&2; exit 1; }
    patch -p1 --batch < "$SUSFS_PATCH"
    check_no_rejects "$KERNEL_DIR" "50_add_susfs_in_gki-android15-6.6.patch"

    # Guard VMA_PAD_START if missing in fs/proc/task_mmu.c
    if [ -f "$KERNEL_DIR/fs/proc/task_mmu.c" ] && grep -q 'VMA_PAD_START(' "$KERNEL_DIR/fs/proc/task_mmu.c" && \
       ! grep -qE '#include <linux/pgsize_migration(_inline)?\.h>|define VMA_PAD_START' "$KERNEL_DIR/fs/proc/task_mmu.c"; then
        sed -i '1a #ifndef VMA_PAD_START\n#define VMA_PAD_START(vma) ((vma)->vm_end)\n#endif' "$KERNEL_DIR/fs/proc/task_mmu.c"
    fi

    SUSFS_VERSION="$(grep -E '^#define SUSFS_VERSION' "$KERNEL_DIR/include/linux/susfs.h" | awk '{print $3}' | tr -d '"' || echo 'unknown')"
    echo "[+] SUSFS version: $SUSFS_VERSION (${SUSFS_COMMIT:0:12})"

    # FinaSU compatibility stub only if susfs_is_fuse_dirent_sus_path is referenced without definition
    PATH_HIDE_C="$KERNEL_DIR/drivers/kernelsu/feature/path_hide.c"
    if [ "$ROOT_IMPL" = "finasu" ] && [ -f "$PATH_HIDE_C" ] && grep -qw "susfs_is_fuse_dirent_sus_path" "$PATH_HIDE_C"; then
        if ! grep -rq "susfs_is_fuse_dirent_sus_path" "$KERNEL_DIR/fs/" "$KERNEL_DIR/include/linux/"; then
            if [ "$ALLOW_MISSING_FUSE_SUSFS_HOOK" = "1" ]; then
                echo "::warning::Adding weak compat stub for susfs_is_fuse_dirent_sus_path in FinaSU path_hide.c"
                python3 - "$PATH_HIDE_C" <<'PY'
import pathlib, re, sys
p = pathlib.Path(sys.argv[1])
src = p.read_text(encoding="utf-8")
orig = src
src = re.sub(r'^\s*(?:extern\s+)?[a-zA-Z0-9_\s\*]+?\bsusfs_is_fuse_dirent_sus_path\s*\([^;]*\)\s*;\s*\n', '', src, flags=re.M)
src = re.sub(r'(\bbool\s+hidden)\s*;', r'\1 = false;', src)
if "susfs_is_fuse_dirent_sus_path" in src and "__attribute__((weak))" not in src:
    stub = "\n#ifndef KSU_SUSFS_FUSE_DIRENT_WEAK_STUB\n#define KSU_SUSFS_FUSE_DIRENT_WEAK_STUB\n__attribute__((weak)) bool susfs_is_fuse_dirent_sus_path(void) { return false; }\n#endif\n"
    m = list(re.finditer(r'^#include\b.*$', src, flags=re.M))
    pos = m[-1].end() if m else 0
    src = src[:pos] + "\n" + stub + src[pos:]
if src != orig:
    p.write_text(src, encoding="utf-8")
PY
            else
                echo "ERROR: Missing susfs_is_fuse_dirent_sus_path for FinaSU" >&2
                exit 1
            fi
        fi
    fi

    if [ -f "$ROOT_SRC_DIR/kernel/tools/check_susfs_inline.sh" ]; then
        sh "$ROOT_SRC_DIR/kernel/tools/check_susfs_inline.sh" "$KERNEL_DIR"
    fi
else
    echo "=== [3/8] Skipping SUSFS (disabled for ${ROOT_IMPL}) ==="
fi

# 6.6+ clang-18 fix for selinux_hide.c across all root flavors
for f in $(find "$ROOT_SRC_DIR" -name selinux_hide.c -not -path '*/.git/*' 2>/dev/null || true); do
    if grep -q "extern void security_dump_masked_av_fn" "$f"; then
        sed -i 's/if (security_dump_masked_av_fn)/if (\&security_dump_masked_av_fn)/g' "$f"
        sed -i 's/if (security_dump_masked_av_fn != NULL)/if (\&security_dump_masked_av_fn != NULL)/g' "$f"
        sed -i 's/if (context_struct_compute_av_fn)/if (\&context_struct_compute_av_fn)/g' "$f"
        sed -i 's/if (context_struct_compute_av_fn != NULL)/if (\&context_struct_compute_av_fn != NULL)/g' "$f"
        echo "[+] Patched $f (extern-function form)"
    elif grep -q "if (security_dump_masked_av_fn" "$f"; then
        sed -i 's/if (security_dump_masked_av_fn)/if (security_dump_masked_av_fn != NULL)/g' "$f"
        sed -i 's/if (context_struct_compute_av_fn)/if (context_struct_compute_av_fn != NULL)/g' "$f"
        echo "[+] Patched $f (pointer form)"
    fi
    if grep -q "^static int security_context_to_sid_with_policy" "$f"; then
        sed -i 's/^static int security_context_to_sid_with_policy/int security_context_to_sid_with_policy/g' "$f"
        sed -i 's/^static int security_sid_to_context_with_policy/int security_sid_to_context_with_policy/g' "$f"
        sed -i 's/^static void security_compute_av_user_with_policy/void security_compute_av_user_with_policy/g' "$f"
        sed -i 's/^static void __nocfi security_compute_av_user_with_policy/void __nocfi security_compute_av_user_with_policy/g' "$f"
        echo "[+] Stripped static from helpers in $f"
    fi
done

# ------------------------------------------------------------------------------
# [4/8] WildKernels/kernel_patches (Unicode fix, Ptrace fix, Hide ADB, BBRv3, NTSync, Perf)
# ------------------------------------------------------------------------------
echo "=== [4/8] Cloning WildKernels/kernel_patches (${WILDKERNELS_REF}) ==="
WK_DIR="$EXT_DIR/wildkernels_patches"
clone_checkout "$WILDKERNELS_URL" "$WILDKERNELS_REF" "$WK_DIR" "main"
WILDKERNELS_COMMIT="$(git -C "$WK_DIR" rev-parse HEAD)"

PTRACE_STATUS="skipped"
if [ "$APPLY_WILDKERNELS_PTRACE_FIX" = "1" ]; then
    if grep -q 'ptrace_notify(int exit_code, unsigned long message)' "$KERNEL_DIR/include/linux/ptrace.h"; then
        echo "[+] Ptrace leak fix already present upstream in Linux 6.6"
        PTRACE_STATUS="upstream-present"
    else
        patch -p1 -F3 --batch --forward < "$WK_DIR/gki_ptrace.patch"
        PTRACE_STATUS="patched"
    fi
fi

UNICODE_STATUS="disabled"
if [ "$APPLY_WILDKERNELS_UNICODE_FIX" = "1" ]; then
    echo "[+] Applying unicode_bypass_fix_6.1+.patch"
    patch -p1 --batch --forward < "$WK_DIR/common/unicode_bypass_fix_6.1+.patch"
    UNICODE_STATUS="applied"
fi

HIDE_ADB_STATUS="disabled"
if [ "$APPLY_WILDKERNELS_HIDE_ADB" = "1" ]; then
    if [ "$USE_SUSFS" = "1" ]; then
        echo "[+] Applying hide_adb_jdwp_sockets.patch"
        if patch -p1 -F3 --batch --forward < "$WK_DIR/common/hide_adb_jdwp_sockets.patch"; then
            HIDE_ADB_STATUS="applied"
        else
            echo "::warning::hide_adb_jdwp_sockets.patch did not apply cleanly; continuing"
            find "$KERNEL_DIR" -maxdepth 4 -name '*.rej' -delete
            HIDE_ADB_STATUS="failed-skipped"
        fi
    else
        echo "[-] Skipping hide_adb_jdwp_sockets.patch (requires SUSFS)"
        HIDE_ADB_STATUS="skipped-no-susfs"
    fi
fi

BBRV3_STATUS="disabled"
if [ "$APPLY_BBRV3" = "1" ]; then
    echo "[+] Applying BBRv3 backport for android15-6.6"
    patch -p1 --batch --forward < "$WK_DIR/common/bbrv3/0001-net-tcp-backport-BBRv3-to-android15-6.6.patch"
    check_no_rejects "$KERNEL_DIR" "BBRv3 patch"
    BBRV3_STATUS="applied"
fi

NTSYNC_STATUS="disabled"
if [ "$APPLY_NTSYNC" = "1" ]; then
    echo "[+] Applying NTSync patches for android15-6.6"
    patch -p1 --batch --forward < "$WK_DIR/common/ntsync/ntsync_compat_android15-6.6.patch"
    patch -p1 --batch --forward < "$WK_DIR/common/ntsync/ntsync_base.patch"
    check_no_rejects "$KERNEL_DIR" "NTSync patches"
    NTSYNC_STATUS="applied"
fi

PERF_STATUS="disabled"
PERF_APPLIED_COUNT=0
if [ "$APPLY_PERF" = "1" ]; then
    echo "[+] Applying WildKernels performance patches"
    for p in \
        optimized_mem_operations.patch \
        file_struct_8bytes_align.patch \
        reduce_cache_pressure.patch \
        mem_opt_prefetch.patch \
        optimise_memcmp.patch \
        minimise_wakeup_time.patch \
        int_sqrt.patch \
        reduce_gc_thread_sleep_time.patch \
        add_timeout_wakelocks_globally.patch \
        f2fs_reduce_congestion.patch \
        reduce_freeze_timeout.patch \
        avoid_extra_s2idle_wake_attempts.patch \
        disable_cache_hot_buddy.patch \
        f2fs_enlarge_min_fsync_blocks.patch \
        increase_ext4_default_commit_age.patch \
        increase_sk_mem_packets.patch \
        reduce_pci_pme_wakeups.patch \
        silence_irq_cpu_logspam.patch \
        silence_system_logspam.patch; do
        echo "  -> $p"
        patch -p1 -F3 --batch --forward < "$WK_DIR/common/$p"
        PERF_APPLIED_COUNT=$((PERF_APPLIED_COUNT + 1))
    done
    echo "  -> clear_page_16bytes_align.patch (6.6 __pi_clear_page)"
    sed -e 's/SYM_FUNC_START_PI(clear_page)/SYM_FUNC_START_PI(__pi_clear_page)/' \
        "$WK_DIR/common/clear_page_16bytes_align.patch" | patch -p1 -F3 --batch --forward
    PERF_APPLIED_COUNT=$((PERF_APPLIED_COUNT + 1))
    check_no_rejects "$KERNEL_DIR" "Performance patches"
    PERF_STATUS="applied (${PERF_APPLIED_COUNT} patches)"
fi

# ------------------------------------------------------------------------------
# [5/8] Baseband Guard (partition protection)
# ------------------------------------------------------------------------------
BASEBAND_GUARD_COMMIT="disabled"
if [ "$APPLY_BASEBAND_GUARD" = "1" ]; then
    echo "=== [5/8] Setting up Baseband Guard ==="
    BBG_DIR="$KERNEL_DIR/Baseband-guard"
    rm -rf "$BBG_DIR" "$KERNEL_DIR/security/baseband-guard"
    clone_checkout "$BASEBAND_GUARD_URL" "$BASEBAND_GUARD_REF" "$BBG_DIR" "main"
    BASEBAND_GUARD_COMMIT="$(git -C "$BBG_DIR" rev-parse HEAD)"
    (cd "$KERNEL_DIR" && sh "$BBG_DIR/setup.sh" "$BASEBAND_GUARD_REF")
    sed -i '/^config LSM$/,/^help$/{ /^[[:space:]]*default/ { /baseband_guard/! s/selinux/selinux,baseband_guard/ } }' "$KERNEL_DIR/security/Kconfig"
    grep -q 'baseband_guard' "$KERNEL_DIR/security/Kconfig" || { echo "ERROR: baseband_guard missing from security/Kconfig" >&2; exit 1; }
    echo "[+] Baseband Guard integrated (${BASEBAND_GUARD_COMMIT:0:12})"
else
    echo "=== [5/8] Skipping Baseband Guard ==="
fi

# ------------------------------------------------------------------------------
# [6/8] DroidSpaces (container runtime patches)
# ------------------------------------------------------------------------------
DROIDSPACES_COMMIT="disabled"
if [ "$APPLY_DROIDSPACES" = "1" ]; then
    echo "=== [6/8] Applying DroidSpaces patches ==="
    DS_DIR="$EXT_DIR/Droidspaces-OSS"
    clone_checkout "$DROIDSPACES_URL" "$DROIDSPACES_REF" "$DS_DIR" "main"
    DROIDSPACES_COMMIT="$(git -C "$DS_DIR" rev-parse HEAD)"

    DS_IPC_PATCH="$DS_DIR/Documentation/resources/kernel-patches/GKI/below-kernel-6.12/001.GKI-below-6.12-fix_sysvipc_kabi_6_7_8.patch"
    [ -f "$DS_IPC_PATCH" ] || { echo "ERROR: Missing $DS_IPC_PATCH" >&2; exit 1; }
    patch -p1 --batch --forward < "$DS_IPC_PATCH"

    DS_ANON_PATCH="$WK_DIR/common/droidspaces/fix_anon_dev_order_6.6.patch"
    [ -f "$DS_ANON_PATCH" ] || { echo "ERROR: Missing $DS_ANON_PATCH" >&2; exit 1; }
    patch -p1 --batch --forward < "$DS_ANON_PATCH"

    # Keep stock anon dev numbers for any fs already =y in lake_defconfig
    if grep -qx 'CONFIG_POSIX_MQUEUE=y' "$KERNEL_DIR/arch/arm64/configs/lake_defconfig"; then
        sed -i 's/FS_USERNS_MOUNT | FS_ANON_DEV_HIGH,/FS_USERNS_MOUNT,/' "$KERNEL_DIR/ipc/mqueue.c"
    fi
    if grep -qx 'CONFIG_DEVTMPFS=y' "$KERNEL_DIR/arch/arm64/configs/lake_defconfig"; then
        sed -i '/^\t\.fs_flags = FS_ANON_DEV_HIGH,$/d' "$KERNEL_DIR/drivers/base/devtmpfs.c"
    fi

    check_no_rejects "$KERNEL_DIR" "DroidSpaces patches"
    echo "[+] DroidSpaces patches applied (${DROIDSPACES_COMMIT:0:12})"
else
    echo "=== [6/8] Skipping DroidSpaces ==="
fi

# ------------------------------------------------------------------------------
# [7/8] Optional NoMount in-kernel integration (metamodule zip is preferred on v2.4+)
# ------------------------------------------------------------------------------
NOMOUNT_COMMIT="metamodule-only"
if [ "$APPLY_NOMOUNT_INKERNEL" = "1" ]; then
    echo "=== [7/8] Integrating NoMount in-kernel ==="
    NM_DIR="$EXT_DIR/nomount"
    clone_checkout "$NOMOUNT_URL" "$NOMOUNT_REF" "$NM_DIR" "dev"
    NOMOUNT_COMMIT="$(git -C "$NM_DIR" rev-parse HEAD)"
    if [ -f "$NM_DIR/kernel/setup.sh" ]; then
        (cd "$KERNEL_DIR" && sh "$NM_DIR/kernel/setup.sh" "$NOMOUNT_REF") || \
            echo "::warning::NoMount in-kernel setup.sh failed; continuing with metamodule mode"
    fi
else
    echo "=== [7/8] NoMount in-kernel skipped (ships as metamodule release ZIP) ==="
fi

# ------------------------------------------------------------------------------
# [8/8] Write build metadata
# ------------------------------------------------------------------------------
echo "=== [8/8] Writing metadata ==="
META_FILE="${META_FILE:-$EXT_DIR/versions.env}"
cat > "$META_FILE" <<EOF
ROOT_IMPL=$ROOT_IMPL
ROOT_REPO_SLUG=$ROOT_REPO_SLUG
ROOT_REF=$EFFECTIVE_ROOT_REF
ROOT_COMMIT=$ROOT_COMMIT
USE_SUSFS=$USE_SUSFS
SUSFS_URL=$SUSFS_URL
SUSFS_REF=$EFFECTIVE_SUSFS_REF
SUSFS_COMMIT=$SUSFS_COMMIT
SUSFS_VERSION=$SUSFS_VERSION
WILDKERNELS_REF=$WILDKERNELS_REF
WILDKERNELS_COMMIT=$WILDKERNELS_COMMIT
PTRACE_STATUS=$PTRACE_STATUS
UNICODE_STATUS=$UNICODE_STATUS
HIDE_ADB_STATUS=$HIDE_ADB_STATUS
BBRV3_STATUS=$BBRV3_STATUS
NTSYNC_STATUS=$NTSYNC_STATUS
PERF_STATUS="$PERF_STATUS"
BASEBAND_GUARD_REF=$BASEBAND_GUARD_REF
BASEBAND_GUARD_COMMIT=$BASEBAND_GUARD_COMMIT
DROIDSPACES_REF=$DROIDSPACES_REF
DROIDSPACES_COMMIT=$DROIDSPACES_COMMIT
NOMOUNT_COMMIT=$NOMOUNT_COMMIT
OUT_DIR=$OUT_DIR
EOF

echo "[+] Setup complete for ${ROOT_IMPL}!"
