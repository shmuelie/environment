#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
DEFAULT_PACKAGES=(bash git nano tmux gh)

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS] [PACKAGE...]

Idempotently symlink Stow-compatible dotfile packages into TARGET (default: $HOME).

Options:
  --target DIR       Target root directory (default: $HOME)
  --dry-run          Print planned link actions without modifying the filesystem
  --backup           Back up conflicting existing files before replacing with symlinks
  --emit-dsc         Emit a resolved DSC v3 YAML manifest (Shmuelie.Dsc.FileSystem/SymbolicLink)
                     for the selected packages targeting TARGET
  --emit-dev-setup   (Deprecated; prefer --emit-dsc) Emit a v1 dev-setup JSON manifest
                     merging dev-setup.json with resolved dotfile symlink resources (requires jq)
  -h, --help         Show this help message

Default packages:
  bash, git, nano, tmux, gh

Optional packages (pass explicitly to install):
  htop, mc
EOF
}

link_file() {
    local src="$1" dst="$2" dry_run="$3" backup="$4"
    local dst_dir current_target backup_path

    dst_dir=$(dirname -- "$dst")

    if [ -L "$dst" ]; then
        current_target=$(readlink -- "$dst") || return 1
        if [ "$current_target" = "$src" ]; then
            printf '  [ok]     %s -> %s\n' "$dst" "$src"
            return 0
        fi
    fi

    if [ -e "$dst" ] || [ -L "$dst" ]; then
        if [ "$backup" -ne 1 ]; then
            printf '  [error]  %s already exists (re-run with --backup to preserve and replace)\n' "$dst" >&2
            return 1
        fi
        backup_path="${dst}.bak.$(date +%Y%m%d-%H%M%S)"
        if [ "$dry_run" -eq 1 ]; then
            printf '  [dry-run] mv %s -> %s\n' "$dst" "$backup_path"
        else
            mv -- "$dst" "$backup_path" || return 1
            printf '  [backup] %s -> %s\n' "$dst" "$backup_path"
        fi
    fi

    if [ "$dry_run" -eq 1 ]; then
        printf '  [dry-run] ln -s %s -> %s\n' "$src" "$dst"
    else
        mkdir -p -- "$dst_dir" || return 1
        ln -s -- "$src" "$dst" || return 1
        printf '  [link]   %s -> %s\n' "$dst" "$src"
    fi
}

install_package() {
    local pkg="$1" target="$2" dry_run="$3" backup="$4"
    local pkg_dir="$SCRIPT_DIR/$pkg"
    local src rel dst failed=0

    if [ ! -d "$pkg_dir" ]; then
        printf 'Unknown package directory: %s\n' "$pkg" >&2
        return 1
    fi

    printf '==> Package: %s\n' "$pkg"
    while IFS= read -r -d '' src; do
        rel=${src#"$pkg_dir"/}
        case "$rel" in
            *.local) continue ;;
        esac
        dst="$target/$rel"
        if ! link_file "$src" "$dst" "$dry_run" "$backup"; then
            failed=1
        fi
    done < <(find "$pkg_dir" -mindepth 1 \( -type f -o -type l \) -print0 | sort -z)

    return "$failed"
}

yaml_quote() {
    local s="$1"
    s=${s//\\/\\\\}
    s=${s//\"/\\\"}
    printf '"%s"' "$s"
}

emit_dsc() {
    local target="$1"
    shift
    local -a packages=("$@")
    local pkg pkg_dir src rel dst

    target=${target%/}
    [ -n "$target" ] || target="/"

    printf '%s\n' "\$schema: https://aka.ms/dsc/schemas/v3/bundled/config/document.json"
    printf '%s\n' 'resources:'

    for pkg in "${packages[@]}"; do
        pkg_dir="$SCRIPT_DIR/$pkg"
        if [ ! -d "$pkg_dir" ]; then
            printf 'Unknown package directory: %s\n' "$pkg" >&2
            return 1
        fi
        while IFS= read -r -d '' src; do
            rel=${src#"$pkg_dir"/}
            case "$rel" in
                *.local) continue ;;
            esac
            if [ "$target" = "/" ]; then
                dst="/$rel"
            else
                dst="$target/$rel"
            fi
            printf '  - name: %s\n' "$(yaml_quote "Symlink $pkg $rel")"
            printf '    type: Shmuelie.Dsc.FileSystem/SymbolicLink\n'
            printf '    properties:\n'
            printf '      path: %s\n' "$(yaml_quote "$dst")"
            printf '      target: %s\n' "$(yaml_quote "$src")"
        done < <(find "$pkg_dir" -mindepth 1 \( -type f -o -type l \) -print0 | sort -z)
    done
}

emit_dev_setup() {
    local target="$1"
    shift
    local -a packages=("$@")
    local manifest="$SCRIPT_DIR/dev-setup.json"
    local pkg pkg_dir src rel dst symlink_entries

    printf 'Warning: --emit-dev-setup and dev-setup.json are deprecated; use --emit-dsc and dsc/*.dsc.yaml instead.\n' >&2

    command -v jq >/dev/null 2>&1 || {
        printf 'Error: --emit-dev-setup requires jq\n' >&2
        return 1
    }

    target=${target%/}
    [ -n "$target" ] || target="/"

    symlink_entries=$(
        for pkg in "${packages[@]}"; do
            pkg_dir="$SCRIPT_DIR/$pkg"
            if [ ! -d "$pkg_dir" ]; then
                printf 'Unknown package directory: %s\n' "$pkg" >&2
                return 1
            fi
            while IFS= read -r -d '' src; do
                rel=${src#"$pkg_dir"/}
                case "$rel" in
                    *.local) continue ;;
                esac
                if [ "$target" = "/" ]; then
                    dst="/$rel"
                else
                    dst="$target/$rel"
                fi
                jq -cn --arg path "$dst" --arg target "$src" \
                    '{type: "symlink", path: $path, target: $target, force: false}'
            done < <(find "$pkg_dir" -mindepth 1 \( -type f -o -type l \) -print0 | sort -z)
        done | jq -s '.'
    ) || return 1

    if [ -f "$manifest" ]; then
        jq --argjson symlinks "$symlink_entries" \
            '{version: .version, resources: ($symlinks + .resources)}' \
            "$manifest"
    else
        jq -n --argjson symlinks "$symlink_entries" \
            '{version: 1, resources: $symlinks}'
    fi
}

main() {
    local target="$HOME" dry_run=0 backup=0 emit_manifest=0 emit_dsc_config=0
    local -a packages=()
    local pkg failed=0

    while [ "$#" -gt 0 ]; do
        case "$1" in
            --target)
                [ "$#" -ge 2 ] || { printf 'Missing value for --target\n' >&2; return 2; }
                target="$2"
                shift 2
                ;;
            --dry-run)
                dry_run=1
                shift
                ;;
            --backup)
                backup=1
                shift
                ;;
            --emit-dsc)
                emit_dsc_config=1
                shift
                ;;
            --emit-dev-setup)
                emit_manifest=1
                shift
                ;;
            -h|--help)
                usage
                return 0
                ;;
            --)
                shift
                while [ "$#" -gt 0 ]; do
                    packages+=("$1")
                    shift
                done
                ;;
            -*)
                printf 'Unknown option: %s\n' "$1" >&2
                usage >&2
                return 2
                ;;
            *)
                packages+=("$1")
                shift
                ;;
        esac
    done

    if [ "${#packages[@]}" -eq 0 ]; then
        packages=("${DEFAULT_PACKAGES[@]}")
    fi

    for pkg in "${packages[@]}"; do
        case "$pkg" in
            bash|git|nano|tmux|gh|htop|mc) ;;
            *)
                printf 'Unsupported Unix package: %s (expected one of: bash git nano tmux gh htop mc)\n' "$pkg" >&2
                return 2
                ;;
        esac
    done

    if [ "$emit_dsc_config" -eq 1 ] && [ "$emit_manifest" -eq 1 ]; then
        printf 'Cannot combine --emit-dsc and --emit-dev-setup\n' >&2
        return 2
    fi

    if [ "$emit_dsc_config" -eq 1 ]; then
        emit_dsc "$target" "${packages[@]}"
        return $?
    fi

    if [ "$emit_manifest" -eq 1 ]; then
        emit_dev_setup "$target" "${packages[@]}"
        return $?
    fi

    for pkg in "${packages[@]}"; do
        if ! install_package "$pkg" "$target" "$dry_run" "$backup"; then
            failed=1
        fi
    done

    return "$failed"
}

main "$@"
