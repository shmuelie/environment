#!/usr/bin/env bash

as_root() {
    if [ "$EUID" -eq 0 ]; then
        "$@"
    else
        sudo -- "$@"
    fi
}

source_cmake() {
    local cmake_bin="${UPGRADE_CMAKE:-cmake}"
    command -v "$cmake_bin" >/dev/null 2>&1 || {
        source_error "CMake binary not found: $cmake_bin"
        return 1
    }
    "$cmake_bin" "$@"
}

section() { printf '\n\033[1;34m==> %s\033[0m\n' "$1"; }

source_error() { printf 'Source updater: %s\n' "$*" >&2; return 1; }

helper_error() { printf 'Bash helpers: %s\n' "$*" >&2; return 1; }

usage() {
    printf '%s\n' \
        "Usage: $0 [--configure-sources|--sources-only [PROJECT]]" \
        "       $0 --system-only" \
        "       $0 --helpers-only" \
        "       $0 --help" \
        "Projects: ncurses nano tmux bloaty valkyrie sasquatch (default: all present)" \
        "No arguments: run Bash helper updates (if cloned), system updates, then source updates (if cloned)." \
        "Environment overrides:" \
        "  SOURCE_REPOS             Base repo checkout dir (default: \$HOME/sources/repos)" \
        "  COPILOT_UPDATE_CHANNEL   Copilot CLI update channel (default: stable; e.g. prerelease)" \
        "  UPGRADE_CMAKE            CMake executable for source builds (default: cmake)" \
        "--system-only: update installed packages and runtimes without touching git checkouts." \
        "--helpers-only: fast-forward shmuelie/bash-scripts/main and refresh per-user links." \
        "--configure-sources: configure existing source revisions without fetching or building." \
        "--sources-only: fetch, detach at the selected revision, build, and install sources."
}

# Resolve both administrative directories and the backlink, not just a .git path.
verify_source_worktree() {
    local dir="$1" primary="$2" top git_dir common primary_git backlink changes
    [ -d "$dir" ] || { source_error "Missing release-build worktree: $dir"; return 1; }
    [ -d "$primary" ] || { source_error "Missing primary worktree: $primary"; return 1; }
    top=$(git -C "$dir" rev-parse --show-toplevel) || return
    [ "$top" = "$dir" ] || { source_error "Not the expected worktree root: $dir"; return 1; }
    top=$(git -C "$primary" rev-parse --show-toplevel) || return
    [ "$top" = "$primary" ] || { source_error "Not the expected primary root: $primary"; return 1; }
    git_dir=$(git -C "$dir" rev-parse --absolute-git-dir) || return
    common=$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir) || return
    primary_git=$(git -C "$primary" rev-parse --absolute-git-dir) || return
    if [ "$git_dir" = "$common" ] || [ "$common" != "$primary_git" ]; then
        source_error "Refusing $dir: not a linked worktree of $primary"
        return 1
    fi
    [ -f "$git_dir/gitdir" ] || { source_error "Missing worktree backlink: $git_dir/gitdir"; return 1; }
    IFS= read -r backlink < "$git_dir/gitdir" || return
    backlink=$(realpath -e -- "$backlink") || return
    [ "$backlink" = "$dir/.git" ] || { source_error "Worktree registration does not point to $dir"; return 1; }
    if git -C "$dir" symbolic-ref --quiet HEAD >/dev/null; then
        source_error "Refusing attached worktree: $dir (release-build must already be detached)"
        return 1
    fi
    git -C "$dir" rev-parse --verify 'HEAD^{commit}' >/dev/null || return
    changes=$(git -C "$dir" status --porcelain --untracked-files=no --ignore-submodules=untracked) || return
    [ -z "$changes" ] || { source_error "Tracked local changes in $dir; refusing to proceed"; return 1; }
}

select_source_revision() {
    local tags latest_tag remote_head target
    git fetch --tags --quiet --no-recurse-submodules origin || return
    tags=$(git tag --sort=-v:refname) || return
    latest_tag=${tags%%$'\n'*}
    if [ -n "$latest_tag" ]; then
        printf '  Latest version-sorted tag: %s\n' "$latest_tag"
        target=$(git rev-parse --verify "refs/tags/$latest_tag^{commit}") || return
    else
        git remote set-head origin --auto || {
            source_error "Cannot resolve origin/HEAD; no default-branch fallback is safe"
            return 1
        }
        remote_head=$(git symbolic-ref refs/remotes/origin/HEAD) || return
        case "$remote_head" in
            refs/remotes/origin/HEAD) source_error "Invalid origin/HEAD"; return 1 ;;
            refs/remotes/origin/*) ;;
            *) source_error "Unexpected origin/HEAD target: $remote_head"; return 1 ;;
        esac
        printf '  No tags; using %s\n' "$remote_head"
        target=$(git rev-parse --verify "$remote_head^{commit}") || return
    fi
    git checkout --quiet --detach --no-overwrite-ignore --no-recurse-submodules "$target"
}

update_source_submodules() {
    local keys key name path status
    [ -f .gitmodules ] || return 0
    if keys=$(git config --file .gitmodules --name-only --get-regexp '^submodule\..*\.path$'); then
        while IFS= read -r key; do
            path=$(git config --file .gitmodules --get "$key") || return
            name=${key#submodule.}
            name=${name%.path}
            git -c "submodule.$name.update=!git checkout --quiet --detach --no-overwrite-ignore --no-recurse-submodules" \
                submodule update --init -- "$path" || return
            (cd -- "$path" && update_source_submodules) || return
        done <<< "$keys"
    else
        status=$?
        [ "$status" -eq 1 ] || return "$status"
    fi
}

nano_gnulib_settings() {
    local script url_line hash_line tail expected url hash
    local url_pattern='^gnulib_url="([[:alnum:]_./:@%+~-]+)"$'
    local hash_pattern='^gnulib_hash="([0-9a-f]{40})"$'
    script=$(awk '
        /^[[:space:]]*#/ || /^[[:space:]]*$/ { next }
        { sub(/^[[:space:]]+/, ""); sub(/[[:space:]]+$/, "") }
        /^modules="$/ { if (seen++) exit 1; modules = 1; print "modules=\"\""; next }
        modules {
            if ($0 == "\"") { modules = 0; next }
            if ($0 !~ /^[[:alnum:]_-]+$/) exit 1
            next
        }
        { print }
        END { if (modules || !seen) exit 1 }
    ' autogen.sh) || { source_error "Unrecognized Nano autogen.sh layout"; return 1; }
    url_line=${script%%$'\n'*}
    tail=${script#*$'\n'}
    hash_line=${tail%%$'\n'*}
    [[ "$url_line" =~ $url_pattern ]] || { source_error "Nano gnulib_url must be a literal URL"; return 1; }
    url=${BASH_REMATCH[1]}
    [[ "$hash_line" =~ $hash_pattern ]] || { source_error "Nano gnulib_hash must be a literal full commit hash"; return 1; }
    hash=${BASH_REMATCH[1]}
    # shellcheck disable=SC2016
    expected='modules=""
if [ ! -d "gnulib" ]; then
git clone --depth=2222 ${gnulib_url}
fi
cd gnulib >/dev/null || exit 1
curr_hash=$(git log -1 --format=%H)
if [ "${gnulib_hash}" != "${curr_hash}" ]; then
echo "Pulling..."
git pull
git checkout --force ${gnulib_hash}
fi
cd .. >/dev/null || exit 1
rm -rf lib
echo "Gnulib-tool..."
./gnulib/gnulib-tool --import ${modules}
echo
echo "Autoreconf..."
autoreconf --install --symlink --force
echo "Done."'
    [ "$script" = "$url_line"$'\n'"$hash_line"$'\n'"$expected" ] || {
        source_error "Unrecognized Nano autogen.sh layout; refusing its dependency commands"
        return 1
    }
    printf '%s\n%s\n' "$hash" "$url"
}

nano_gnulib_remote_url() {
    local url="$1" repo
    case "$url" in
        git://git.sv.gnu.org/*) repo=${url#git://git.sv.gnu.org/} ;;
        git://git.savannah.gnu.org/*) repo=${url#git://git.savannah.gnu.org/} ;;
        https://git.sv.gnu.org/git/*) repo=${url#https://git.sv.gnu.org/git/} ;;
        https://git.sv.gnu.org/r/*) repo=${url#https://git.sv.gnu.org/r/} ;;
        https://git.sv.gnu.org/*) repo=${url#https://git.sv.gnu.org/} ;;
        https://git.savannah.gnu.org/git/*) repo=${url#https://git.savannah.gnu.org/git/} ;;
        https://git.savannah.gnu.org/r/*) repo=${url#https://git.savannah.gnu.org/r/} ;;
        https://git.savannah.gnu.org/*) repo=${url#https://git.savannah.gnu.org/} ;;
        https://https.git.savannah.gnu.org/git/*) repo=${url#https://https.git.savannah.gnu.org/git/} ;;
        https://https.git.savannah.gnu.org/r/*) repo=${url#https://https.git.savannah.gnu.org/r/} ;;
        https://*)
            printf '%s\n' "$url"
            return 0
            ;;
        *)
            source_error "Refusing unsupported Nano gnulib URL: $url"
            return 1
            ;;
    esac
    repo=${repo%/}
    [[ "$repo" =~ ^[[:alnum:]_][[:alnum:]_.-]*(/[[:alnum:]_][[:alnum:]_.-]*)*\.git$ ]] || {
        source_error "Refusing unexpected Savannah gnulib repository path: $url"
        return 1
    }
    printf 'https://https.git.savannah.gnu.org/git/%s\n' "$repo"
}

prepare_nano_gnulib() {
    local mode="$1" settings hash url remote_url dir="$PWD/gnulib" staging=""
    local top git_dir changes current_url normalized_current head
    settings=$(nano_gnulib_settings) || return
    hash=${settings%%$'\n'*}
    url=${settings#*$'\n'}
    remote_url=$(nano_gnulib_remote_url "$url") || return
    if [ ! -e "$dir" ] && [ ! -L "$dir" ]; then
        [ "$mode" != configure ] || {
            source_error "Nano configure-only requires provisioned gnulib at $hash"
            return 1
        }
        staging=$(mktemp -d "$PWD/.gnulib.XXXXXX") || return
        if ! (
            git -C "$staging" init --quiet &&
                git -C "$staging" remote add origin "$remote_url" &&
                git -C "$staging" fetch --quiet --depth=1 origin "$hash" &&
                git -C "$staging" checkout --quiet --detach --no-overwrite-ignore --no-recurse-submodules "$hash"
        ) || ! mv --no-clobber --no-target-directory -- "$staging" "$dir"; then
            rm -rf -- "$staging"
            return 1
        fi
        if [ -e "$staging" ] || [ -L "$staging" ]; then
            rm -rf -- "$staging"
            source_error "Nano gnulib destination appeared during preparation: $dir"
            return 1
        fi
    fi
    top=$(git -C "$dir" rev-parse --show-toplevel) || return
    git_dir=$(git -C "$dir" rev-parse --absolute-git-dir) || return
    git_dir=$(realpath -e -- "$git_dir") || return
    if [ "$top" != "$dir" ] || [ "$git_dir" != "$dir/.git" ]; then
        source_error "Nano gnulib must be an independent clone at $dir, not a parent/shared checkout"
        return 1
    fi
    changes=$(git -C "$dir" status --porcelain --untracked-files=no --ignore-submodules=untracked) || return
    [ -z "$changes" ] || { source_error "Tracked local changes in Nano gnulib: $dir"; return 1; }
    if [ "$mode" != configure ]; then
        current_url=$(git -C "$dir" config --get-all remote.origin.url) || {
            source_error "Missing origin URL in Nano gnulib: $dir"
            return 1
        }
        case "$current_url" in
            *$'\n'*)
                source_error "Multiple origin URLs in Nano gnulib: $dir"
                return 1
                ;;
        esac
        normalized_current=$(nano_gnulib_remote_url "$current_url") || return
        if [ "$normalized_current" != "$remote_url" ]; then
            source_error "Unexpected Nano gnulib origin ($current_url); expected $remote_url"
            return 1
        fi
        if [ "$current_url" != "$remote_url" ]; then
            git -C "$dir" remote set-url origin "$remote_url" || return
        fi
        if ! git -C "$dir" cat-file -e "$hash^{commit}" 2>/dev/null; then
            git -C "$dir" fetch --quiet --depth=1 origin "$hash" || return
        fi
        git -C "$dir" checkout --quiet --detach --no-overwrite-ignore --no-recurse-submodules "$hash" || return
    fi
    head=$(git -C "$dir" log -1 --format=%H) || return
    [ "$head" = "$hash" ] || {
        source_error "Nano gnulib is at $head; provision $hash before configure-only"
        return 1
    }
}

run_nano_autogen() (
    # Block the upstream pull/force path even if gnulib changes after preparation.
    # shellcheck disable=SC2329
    git() {
        export -n -f git
        if [ "$#" -eq 3 ] && [ "$1" = log ] && [ "$2" = -1 ] && [ "$3" = --format=%H ]; then
            command git "$@"
        else
            printf 'Nano autogen: unexpected Git command refused: %s\n' "$*" >&2
            return 1
        fi
    }
    export -f git
    bash -e ./autogen.sh
)

prepare_sasquatch_source() {
    local mode="${1:-update}"
    local tree=squashfs4.3 staging="" patch_file="$PWD/patches/patch0.txt"
    local patch_hash="" recorded_hash="" backup=""
    [ -f squashfs4.3.tar.gz ] || {
        source_error "Sasquatch configuration requires the preserved squashfs4.3.tar.gz"
        return 1
    }
    [ -f "$patch_file" ] || { source_error "Missing Sasquatch patch: $patch_file"; return 1; }
    patch_hash=$(sha256sum -- "$patch_file" | awk '{print $1}') || return

    if [ -d "$tree" ] && [ -f "$tree/.upgrade-patch-sha256" ]; then
        IFS= read -r recorded_hash < "$tree/.upgrade-patch-sha256" || recorded_hash=""
    fi

    if [ -e "$tree" ] || [ -L "$tree" ]; then
        if [ "$recorded_hash" = "$patch_hash" ] &&
           [ -f "$tree/squashfs-tools/Makefile" ] && [ -f "$tree/squashfs-tools/unsquashfs.c" ]; then
            printf '  Using the provisioned, patched squashfs4.3 tree; patch matches current revision.\n'
            return 0
        fi
        if [ "$mode" = configure ]; then
            if [ -f "$tree/squashfs-tools/Makefile" ] && [ -f "$tree/squashfs-tools/unsquashfs.c" ]; then
                printf '  Using the provisioned squashfs4.3 tree; existing contents were not changed.\n'
                return 0
            fi
            source_error "Incomplete Sasquatch source tree: $tree (existing contents were not replaced)"
            return 1
        fi
    fi

    staging=$(mktemp -d "$PWD/.sasquatch-configure.XXXXXX") || return
    tree="$staging/squashfs4.3"
    if ! tar -xzf squashfs4.3.tar.gz -C "$staging" --keep-old-files --no-same-owner ||
       ! (cd -- "$tree" && patch --batch --forward -p0 < "$patch_file"); then
        source_error "Sasquatch preparation failed; inspect $staging"
        return 1
    fi
    if [ ! -f "$tree/squashfs-tools/Makefile" ] || [ ! -f "$tree/squashfs-tools/unsquashfs.c" ]; then
        source_error "Incomplete Sasquatch source tree: $tree"
        return 1
    fi
    printf '%s\n' "$patch_hash" > "$tree/.upgrade-patch-sha256" || return

    if [ -e squashfs4.3 ] || [ -L squashfs4.3 ]; then
        backup="squashfs4.3.prev.$$"
        mv --no-clobber --no-target-directory -- squashfs4.3 "$backup" || return
        if ! mv --no-clobber --no-target-directory -- "$tree" squashfs4.3; then
            mv --no-clobber --no-target-directory -- "$backup" squashfs4.3 || true
            return 1
        fi
        rm -rf -- "$backup"
    else
        mv --no-clobber --no-target-directory -- "$tree" squashfs4.3 || return
    fi
    rmdir -- "$staging" || return
    printf '  Prepared squashfs4.3 from the preserved archive and current local patch.\n'
}

configure_source() {
    local project="$1" mode="$2" submodules
    local -a cmake_args=()
    case "$project" in
        ncurses)
            # C23's built-in bool makes ncurses 6.4 redefine bool in C++ headers.
            CFLAGS="${CFLAGS--O2} -std=gnu17" ./configure --prefix=/usr/local
            ;;
        nano) prepare_nano_gnulib "$mode" && run_nano_autogen && ./configure --prefix=/usr/local ;;
        tmux) ./autogen.sh && ./configure --prefix=/usr/local ;;
        bloaty)
            if [ "$mode" != configure ]; then
                update_source_submodules || return
            fi
            submodules=$(git submodule status --recursive) || return
            if [[ "$submodules" =~ (^|$'\n')[-+U] ]]; then
                source_error "Bloaty submodules must be provisioned at the checked-out gitlinks before configuration"
                return 1
            fi
            cmake_args=(
                -S . -B build
                -DCMAKE_BUILD_TYPE=RelWithDebInfo
                -DCMAKE_INSTALL_PREFIX=/usr/local
                -DBLOATY_PREFER_SYSTEM_CAPSTONE=ON
                -DBLOATY_ENABLE_CMAKETARGETS=ON
                -DBUILD_TESTING=ON
            )
            if command -v gcc-12 >/dev/null 2>&1 && command -v g++-12 >/dev/null 2>&1; then
                cmake_args+=(-DCMAKE_C_COMPILER=gcc-12 -DCMAKE_CXX_COMPILER=g++-12)
            fi
            source_cmake "${cmake_args[@]}"
            ;;
        valkyrie) qmake ;;
        sasquatch) prepare_sasquatch_source "$mode" ;;
    esac
}

source_build_ready() {
    case "$1" in
        ncurses) [ -f config.status ] && [ -f Makefile ] && [ -f lib/libncurses.a ] ;;
        nano) [ -f config.status ] && [ -f Makefile ] && [ -x src/nano ] ;;
        tmux) [ -f config.status ] && [ -f Makefile ] && [ -x tmux ] ;;
        bloaty) [ -f build/CMakeCache.txt ] && [ -x build/bloaty ] &&
            { [ -f build/Makefile ] || [ -f build/build.ninja ]; } ;;
        valkyrie) [ -f Makefile ] && [ -x bin/valkyrie ] ;;
        sasquatch) [ -f squashfs4.3/squashfs-tools/Makefile ] &&
            [ -x squashfs4.3/squashfs-tools/sasquatch ] ;;
    esac
}

build_install_source() {
    local cc_bin cmake_bin
    case "$1" in
        bloaty)
            cmake_bin=$(command -v "${UPGRADE_CMAKE:-cmake}") || {
                source_error "CMake binary not found: ${UPGRADE_CMAKE:-cmake}"
                return 1
            }
            "$cmake_bin" --build build --parallel "$(nproc)" &&
                as_root "$cmake_bin" --install build
            ;;
        sasquatch)
            cc_bin="cc"
            if command -v gcc-12 >/dev/null 2>&1; then
                cc_bin="gcc-12"
            fi
            make -C squashfs4.3/squashfs-tools -j"$(nproc)" \
                CC="$cc_bin" EXTRA_CFLAGS="-fcommon -Wno-error=misleading-indentation" &&
                as_root make -C squashfs4.3/squashfs-tools install
            ;;
        *) make -j"$(nproc)" && as_root make install ;;
    esac
}

source_project() (
    local project="$1" mode="$2" required="$3"
    local repo_base="${SOURCE_REPOS:-$HOME/sources/repos}"
    local repo branch dir primary marker head last_success=""
    case "$project" in
        ncurses) repo=gnu/ncurses; branch=master ;;
        nano) repo=gnu/nano; branch=master ;;
        tmux) repo=tmux/tmux; branch=master ;;
        bloaty) repo=google/bloaty; branch=main ;;
        valkyrie) repo=barsnick/valkyrie; branch=valkyrie-qt5-qt6 ;;
        sasquatch) repo=devttys0/sasquatch; branch=master ;;
        *) source_error "Unknown project: $project"; return 1 ;;
    esac
    repo="$repo_base/$repo"
    if [ ! -d "$repo" ]; then
        if [ "$required" -eq 1 ]; then
            source_error "Missing expected repository: $repo"
            return 1
        fi
        return 0
    fi
    repo=$(cd -- "$repo" && pwd -P) || return
    dir="$repo/release-build"
    primary="$repo/$branch"
    verify_source_worktree "$dir" "$primary" || return
    cd -- "$dir" || return
    marker=$(git rev-parse --absolute-git-dir) || return
    marker="$marker/upgrade-last-successful-commit"
    if [ "$mode" = configure ]; then
        section "Configuring $project at its existing revision"
        rm -f -- "$marker" || return
        configure_source "$project" "$mode" || return
        return 0
    fi
    section "Updating $project (from source)"
    select_source_revision || return
    head=$(git rev-parse --verify 'HEAD^{commit}') || return
    if [ -f "$marker" ]; then
        last_success=$(<"$marker") || return
    fi
    if [ "$last_success" = "$head" ] && source_build_ready "$project"; then
        if [ "$project" = nano ]; then
            prepare_nano_gnulib "$mode" || return
        fi
        printf '  %s: selected revision is already built and installed.\n' "$project"
        return 0
    fi
    rm -f -- "$marker" || return
    printf '  Configuring, building and installing %s at %s\n' "$project" "$head"
    configure_source "$project" "$mode" || return
    build_install_source "$project" || return
    printf '%s\n' "$head" > "$marker"
)

run_sources() {
    local mode="$1" selector="$2" project ncurses_failed=0 required=0
    local -a failed=()
    if [ -n "$selector" ]; then
        required=1
    fi
    # ncurses must precede nano and tmux.
    for project in ncurses nano tmux bloaty valkyrie sasquatch; do
        if [ -z "$selector" ] || [ "$selector" = "$project" ]; then
            if [ "$ncurses_failed" -ne 0 ] && { [ "$project" = nano ] || [ "$project" = tmux ]; }; then
                source_error "Skipping $project because ncurses failed"
                failed+=("$project")
                continue
            fi
            if ! source_project "$project" "$mode" "$required"; then
                source_error "$project failed"
                failed+=("$project")
                if [ "$project" = ncurses ]; then
                    ncurses_failed=1
                fi
            fi
        fi
    done
    if [ "${#failed[@]}" -gt 0 ]; then
        source_error "Failed projects: ${failed[*]}"
        return 1
    fi
}

helper_link_is_owned() {
    local link="$1" repo="$2" target
    [ -L "$link" ] || return 1
    target=$(readlink -- "$link") || return
    [ "$target" = "$repo/bin/${link##*/}" ]
}

helper_install_preflight() {
    local repo="$1" prefix="$2" rc="$3" check_rc="$4"
    local file name destination count=0
    [ -f "$repo/install.sh" ] && [ -x "$repo/install.sh" ] &&
        [ -d "$repo/lib" ] && [ -d "$repo/bin" ] &&
        [ -f "$repo/completions/bash/shm-git-completion.bash" ] || {
            helper_error "Incomplete installer layout in $repo"
            return 1
        }
    if { [ -e "$prefix" ] || [ -L "$prefix" ]; } && [ ! -d "$prefix" ]; then
        helper_error "Command prefix is not a directory: $prefix"
        return 1
    fi
    if [ "$check_rc" -eq 1 ]; then
        if [ -L "$rc" ] || { [ -e "$rc" ] && [ ! -f "$rc" ]; }; then
            helper_error "Expected a regular, non-symlink shell configuration: $rc"
            return 1
        fi
        if [ -f "$rc" ]; then
            awk '
                $0 == "# >>> bash-scripts >>>" { if (opened || seen++) exit 1; opened = 1 }
                $0 == "# <<< bash-scripts <<<" { if (!opened) exit 1; opened = 0 }
                END { if (opened) exit 1 }
            ' "$rc" || { helper_error "Malformed or duplicate bash-scripts block in $rc"; return 1; }
            if [ -s "$rc" ] && [ -n "$(tail -c 1 -- "$rc")" ]; then
                helper_error "Shell configuration must end with a newline: $rc"
                return 1
            fi
        fi
    fi
    for file in "$repo"/bin/*; do
        [ -e "$file" ] || [ -L "$file" ] || continue
        name=${file##*/}
        [ -f "$file" ] && [ -x "$file" ] || {
            helper_error "Expected an executable helper file: $file"
            return 1
        }
        git -C "$repo" ls-files --error-unmatch -- "bin/$name" >/dev/null || {
            helper_error "Refusing to install an untracked helper: $file"
            return 1
        }
        destination="$prefix/$name"
        if [ -e "$destination" ] || [ -L "$destination" ]; then
            if [ -d "$destination" ] || ! helper_link_is_owned "$destination" "$repo"; then
                helper_error "Refusing to replace an unrelated command or directory: $destination"
                return 1
            fi
        fi
        count=$((count + 1))
    done
    [ "$count" -gt 0 ] || { helper_error "No commands found in $repo/bin"; return 1; }
}

resolve_bash_scripts_repo() {
    local primary="${SOURCE_REPOS:-$HOME/sources/repos}/shmuelie/bash-scripts/main"
    local fallback="$HOME/.local/share/bash-scripts"
    if [ -d "$primary" ]; then
        printf '%s\n' "$primary"
        return 0
    fi
    if [ -d "$fallback" ]; then
        printf '%s\n' "$fallback"
        return 0
    fi
    return 1
}

update_helpers() (
    local required="${1:-0}"
    local repo=""
    local prefix="$HOME/.local/bin" rc="$HOME/.bashrc"
    local check_rc=1
    local top branch remote upstream changes before target status file link

    if ! repo=$(resolve_bash_scripts_repo); then
        if [ "$required" -eq 1 ]; then
            helper_error "Missing expected checkout (checked ${SOURCE_REPOS:-$HOME/sources/repos}/shmuelie/bash-scripts/main and $HOME/.local/share/bash-scripts)"
            return 1
        fi
        return 0
    fi

    # When ~/.bashrc is symlink-managed (e.g. via shmuelie/environment), only refresh bin symlinks.
    if [ -L "$rc" ]; then
        check_rc=0
    fi

    section "Updating Bash helpers"
    repo=$(cd -- "$repo" && pwd -P) || return
    top=$(git -C "$repo" rev-parse --show-toplevel) || return
    [ "$top" = "$repo" ] || { helper_error "Not the expected repository root: $repo"; return 1; }
    branch=$(git -C "$repo" symbolic-ref --quiet --short HEAD) || {
        helper_error "Expected main, not a detached checkout: $repo"
        return 1
    }
    [ "$branch" = main ] || { helper_error "Expected main, found $branch in $repo"; return 1; }
    remote=$(git -C "$repo" config --get-all remote.origin.url) || {
        helper_error "Missing origin URL in $repo; expected shmuelie/bash-scripts"
        return 1
    }
    case "$remote" in
        https://github.com/shmuelie/bash-scripts|https://github.com/shmuelie/bash-scripts.git|\
        git@github.com:shmuelie/bash-scripts.git|ssh://git@github.com/shmuelie/bash-scripts.git) ;;
        *) helper_error "Unexpected origin for $repo; expected shmuelie/bash-scripts"; return 1 ;;
    esac
    remote=$(git -C "$repo" config --get branch.main.remote) || {
        helper_error "main must track origin/main"; return 1
    }
    upstream=$(git -C "$repo" config --get branch.main.merge) || {
        helper_error "main must track origin/main"; return 1
    }
    [ "$remote" = origin ] && [ "$upstream" = refs/heads/main ] || {
        helper_error "main must track origin/main"
        return 1
    }
    changes=$(git -C "$repo" status --porcelain --untracked-files=all --ignore-submodules=none) || return
    [ -z "$changes" ] || { helper_error "Local changes in $repo; refusing to update"; return 1; }
    helper_install_preflight "$repo" "$prefix" "$rc" "$check_rc" || return
    before=$(git -C "$repo" rev-parse --verify 'HEAD^{commit}') || return
    git -C "$repo" fetch --quiet --no-tags --no-prune --no-recurse-submodules origin \
        refs/heads/main:refs/remotes/origin/main || return
    target=$(git -C "$repo" rev-parse --verify 'refs/remotes/origin/main^{commit}') || return
    if git -C "$repo" merge-base --is-ancestor "$before" "$target"; then
        :
    else
        status=$?
        [ "$status" -eq 1 ] || return "$status"
        helper_error "main has local-only or divergent commits; refusing to update"
        return 1
    fi
    if [ "$before" != "$target" ]; then
        for file in "$repo"/bin/*; do
            [ -f "$file" ] && [ -x "$file" ] || continue
            if ! git -C "$repo" cat-file -e "$target:bin/${file##*/}"; then
                helper_error "Upstream removes installed helper ${file##*/}; refusing this update"
                return 1
            fi
        done
        git -C "$repo" -c submodule.recurse=false merge --quiet --ff-only \
            --no-autostash --no-overwrite-ignore "$target" || return
        printf '  bash-scripts: %s -> %s\n' "$before" "$target"
    else
        printf '  bash-scripts: already at %s; refreshing installation.\n' "$target"
    fi
    helper_install_preflight "$repo" "$prefix" "$rc" "$check_rc" || return
    if [ "$check_rc" -eq 1 ]; then
        "$repo/install.sh" --method symlink --prefix "$prefix" --rc "$rc" || {
            status=$?
            helper_error "Installation failed at $target; resolve the error and retry --helpers-only"
            return "$status"
        }
        awk -v completion="$repo/completions/bash/shm-git-completion.bash" '
            $0 == "# >>> bash-scripts >>>" { inside = 1; next }
            $0 == "# <<< bash-scripts <<<" { inside = 0; next }
            inside && index($0, "source \"" completion "\"") { found = 1 }
            END { if (!found) exit 1 }
        ' "$rc" || {
            helper_error "Installer did not wire the expected Bash completions in $rc"
            return 1
        }
    else
        mkdir -p -- "$prefix" || return
        for file in "$repo"/bin/*; do
            [ -f "$file" ] && [ -x "$file" ] || continue
            ln -sfn -- "$file" "$prefix/${file##*/}" || return
        done
    fi
    for file in "$repo"/bin/*; do
        [ -f "$file" ] && [ -x "$file" ] || continue
        helper_link_is_owned "$prefix/${file##*/}" "$repo" || {
            helper_error "Expected helper link missing: $prefix/${file##*/}"
            return 1
        }
    done
    for link in "$prefix"/*; do
        if helper_link_is_owned "$link" "$repo" && [ ! -e "$repo/bin/${link##*/}" ] &&
            [ ! -L "$repo/bin/${link##*/}" ]; then
            helper_error "Installed helper ${link##*/} has no source; refusing to remove its link"
            return 1
        fi
    done
    printf '  Bash helper installation complete. Open a new shell for refreshed completions.\n'
)

update_zfleet() (
    local installed arch release metadata version url digest package_file="" name package_version package_arch status
    command -v dpkg-query >/dev/null 2>&1 || return 0
    command -v curl >/dev/null 2>&1 || return 0
    command -v python3 >/dev/null 2>&1 || return 0

    installed=$(dpkg-query -W -f='${Package} ${db:Status-Status} ${Version}\n' |
        awk '$1 == "zfleet" && $2 == "installed" { print $3 }') || return
    [ -n "$installed" ] || return 0

    section "Updating zfleet"
    arch=$(dpkg --print-architecture) || return
    case "$arch" in
        amd64|arm64) ;;
        *) printf '  zfleet: no Debian release asset for %s; skipping.\n' "$arch"; return 0 ;;
    esac
    release=$(curl -fsSL --retry 2 --connect-timeout 10 --max-time 30 \
        https://api.github.com/repos/martona/zfleet/releases/latest) || return
    metadata=$(printf '%s' "$release" | python3 -c '
import json
import re
import sys

data = json.load(sys.stdin)
tag = data.get("tag_name")
if not isinstance(tag, str) or not re.fullmatch(r"v?[0-9][0-9A-Za-z.+:~-]*", tag):
    sys.exit("zfleet: unexpected release tag")
arch = sys.argv[1]
name = f"zfleet-linux-{arch}.deb"
assets = [asset for asset in data.get("assets", []) if asset.get("name") == name]
if len(assets) != 1:
    sys.exit(f"zfleet: expected one {name} release asset")
asset = assets[0]
url = f"https://github.com/martona/zfleet/releases/download/{tag}/{name}"
if asset.get("browser_download_url") != url:
    sys.exit("zfleet: unexpected release asset URL")
digest = asset.get("digest")
if not isinstance(digest, str) or not re.fullmatch(r"sha256:[0-9a-fA-F]{64}", digest):
    sys.exit("zfleet: release asset is missing a SHA-256 digest")
print(tag[1:] if tag.startswith("v") else tag, url, digest[7:], sep="\n")
' "$arch") || return
    version=${metadata%%$'\n'*}
    metadata=${metadata#*$'\n'}
    url=${metadata%%$'\n'*}
    digest=${metadata#*$'\n'}
    if dpkg --compare-versions "$installed" lt "$version"; then
        :
    else
        status=$?
        [ "$status" -eq 1 ] || {
            printf 'zfleet: could not compare versions %s and %s\n' "$installed" "$version" >&2
            return "$status"
        }
        printf '  zfleet: installed %s; latest release %s (no update needed).\n' "$installed" "$version"
        return 0
    fi

    package_file=$(mktemp --suffix=.deb) || return
    trap 'rm -f -- "$package_file"' EXIT
    curl -fsSL --retry 2 --connect-timeout 10 --max-time 120 --output "$package_file" \
        "$url" || return
    printf '%s  %s\n' "$digest" "$package_file" | sha256sum --check --status || {
        printf 'zfleet: downloaded package SHA-256 mismatch\n' >&2
        return 1
    }
    name=$(dpkg-deb -f "$package_file" Package) || return
    package_version=$(dpkg-deb -f "$package_file" Version) || return
    package_arch=$(dpkg-deb -f "$package_file" Architecture) || return
    if [ "$name" != zfleet ] || [ "$package_version" != "$version" ] || [ "$package_arch" != "$arch" ]; then
        printf 'zfleet: package metadata does not match release (%s %s %s)\n' \
            "$name" "$package_version" "$package_arch" >&2
        return 1
    fi
    as_root apt-get install --no-remove -yqq -- "$package_file" || return
    printf '  zfleet: updated %s -> %s.\n' "$installed" "$version"
)

update_system() {
    local npm_bin outdated copilot_channel

    if command -v apt-get >/dev/null 2>&1; then
        section "Updating APT packages"
        as_root apt-get update -qq || return
        as_root apt-get full-upgrade -yqqf --autoremove || return
    fi

    update_zfleet || return

    if command -v package-update >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
        section "Updating packages via package-update"
        package-update || return
    else
        if command -v npm >/dev/null 2>&1; then
            section "Updating global npm packages"
            npm_bin=$(command -v npm)
            case "$npm_bin" in
                "$HOME"/*) npm update -g --silent || return ;;
                *) as_root npm update -g --silent || return ;;
            esac
        fi

        if command -v pip3 >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
            outdated=$(pip3 list --user --outdated --format=json) || return
            if [ -n "$outdated" ] && [ "$outdated" != "[]" ]; then
                section "Updating pip user packages"
                printf '%s' "$outdated" | python3 -c "
import sys, json
for p in json.load(sys.stdin):
    print(p['name'])
" | xargs -r pip3 install --user --upgrade -q || return
            fi
        fi
    fi

    if command -v rustup >/dev/null 2>&1; then
        section "Updating Rust toolchain"
        rustup update >/dev/null || return
    fi

    if command -v cargo >/dev/null 2>&1; then
        if command -v cargo-install-update >/dev/null 2>&1; then
            section "Updating cargo-installed binaries"
            cargo install-update -a || return
        else
            local cargo_bins
            cargo_bins=$(cargo install --list 2>/dev/null | awk 'NF == 2 && $1 ~ /^[a-zA-Z0-9_-]+$/ && $2 ~ /^v[0-9].*:$/ { print $1 }') || cargo_bins=""
            if [ -n "$cargo_bins" ]; then
                section "Updating cargo-installed crates.io binaries"
                printf '%s\n' "$cargo_bins" | xargs -r cargo install -q || return
            fi
        fi
    fi

    if command -v copilot >/dev/null 2>&1; then
        section "Updating Copilot CLI"
        copilot_channel="${COPILOT_UPDATE_CHANNEL:-stable}"
        copilot update "$copilot_channel" || return
        if [ -d "$HOME/.copilot/installed-plugins" ]; then
            section "Updating Copilot plugins"
            if command -v copilot-plugin >/dev/null 2>&1 && command -v jq >/dev/null 2>&1; then
                copilot-plugin update --all >/dev/null || return
            else
                copilot plugin update --all >/dev/null || return
            fi
        fi
    fi
}

prepend_existing_path() {
    local dir="$1"
    if [ -d "$dir" ]; then
        case ":$PATH:" in
            *":$dir:"*) ;;
            *) PATH="$dir:$PATH" ;;
        esac
    fi
}

main() {
    local mode=full selector=""
    prepend_existing_path "/usr/local/bin"
    prepend_existing_path "$HOME/.cargo/bin"
    prepend_existing_path "$HOME/.local/bin"
    export PATH

    if [ "$#" -gt 0 ]; then
        case "$1" in
            --configure-sources) mode=configure ;;
            --sources-only) mode=update ;;
            --system-only)
                [ "$#" -eq 1 ] || { usage >&2; return 2; }
                mode=system
                ;;
            --helpers-only)
                [ "$#" -eq 1 ] || { usage >&2; return 2; }
                mode=helpers
                ;;
            --help|-h)
                [ "$#" -eq 1 ] || { usage >&2; return 2; }
                usage
                return 0
                ;;
            *) usage >&2; return 2 ;;
        esac
        [ "$#" -le 2 ] || { usage >&2; return 2; }
        selector=${2:-}
        if [ "$#" -eq 2 ]; then
            case "$selector" in
                ncurses|nano|tmux|bloaty|valkyrie|sasquatch) ;;
                *) source_error "Unknown project: $selector"; usage >&2; return 2 ;;
            esac
        fi
    fi
    if [ "$mode" = full ] || [ "$mode" = helpers ]; then
        if [ "$mode" = helpers ]; then
            update_helpers 1 || return
            printf '\nBash helper updates complete.\n'
            return 0
        fi
        update_helpers 0 || return
    fi
    if [ "$mode" = full ] || [ "$mode" = system ]; then
        update_system || return
    fi
    if [ "$mode" = system ]; then
        printf '\nSystem updates complete; source revisions and helpers were not changed.\n'
        return 0
    fi
    run_sources "$mode" "$selector" || return
    if [ "$mode" = configure ]; then
        printf '\nSource configuration complete (nothing built or installed).\n'
    elif [ "$mode" = update ]; then
        printf '\nSource updates complete.\n'
    else
        printf '\n\033[1;32mAll updates complete.\033[0m\n'
    fi
}

if [[ "${BASH_SOURCE[0]}" = "$0" ]]; then
    set -euo pipefail
    main "$@"
fi
