#!/bin/bash
# ==============================================================================
# tplt.sh - Snippet Manager
#
# Description:
#   A simple CLI tool to manage and insert code templates/snippets from a
#   central repository into your current project.
#
# Features:
#   - Add templates from a remote git repository with overwrite confirmation.
#   - List available templates in a tree view (respects .tpltignore).
#   - Sync templates from remote git repository.
#   - Advanced autocompletion for Zsh and Bash.
#
# Author: Viacheslav Epifanov
# ==============================================================================

# Path to your templates repository
export TPLT_REPO="$HOME/Snippets"

tplt() {
    local cmd="$1"
    shift

    # --- Internal: Sync Helper ---
    _tplt_sync() {
        if [ -d "$TPLT_REPO/.git" ]; then
            echo "🔄 Updating templates from remote..."
            git -C "$TPLT_REPO" pull --rebase --quiet
        fi
    }

    case "$cmd" in
        "add")
            local auto_yes=false
            local path_parts=()
            local current_dir=$(pwd)

            for arg in "$@"; do
                [[ "$arg" == "-y" ]] && auto_yes=true || path_parts+=("$arg")
            done

            local subpath=$(IFS=/; echo "${path_parts[*]}")
            [[ -z "$subpath" ]] && { echo "❌ Error: Specify a template path."; return 1; }

            _tplt_sync

            local src_dir="$TPLT_REPO/$subpath"
            [[ ! -d "$src_dir" ]] && { echo "❌ Error: Path '$subpath' not found."; return 1; }

            # We use a subshell to avoid changing your current shell's directory
            (
                cd "$src_dir" || exit
                # 'find . -type f' lists all files.
                # We pipe it into a loop, but tell 'read' to use the terminal for input.
                find . -type f | while read -r file_path; do
                    # Clean the path (remove leading ./)
                    local rel_path="${file_path#./}"
                    local target="$current_dir/$rel_path"

                    mkdir -p "$(dirname "$target")"

                    if [[ -f "$target" && "$auto_yes" == false ]]; then
                        # < /dev/tty forces the read to wait for YOUR keyboard input
                        echo -n "⚠️  File '$rel_path' already exists. Overwrite? [y/N]: "
                        read -r response < /dev/tty
                        if [[ ! "$response" =~ ^[Yy]$ ]]; then
                            echo "⏭️  Skipped: $rel_path"
                            continue
                        fi
                    fi

                    cp "$file_path" "$target"
                    echo "✅ Copied: $rel_path"
                done
            )
            ;;

        "list")
            echo "📂 Template Structure:"
            
            # --- Build ignore list from .tpltignore ---
            local ignore_list=""
            if [[ -f "$TPLT_REPO/.tpltignore" ]]; then
                # Read line by line, ignore empty lines and comments
                while IFS= read -r line || [[ -n "$line" ]]; do
                    [[ -z "$line" || "$line" =~ ^# ]] && continue
                    # For tree: join with |
                    if [[ -z "$ignore_list" ]]; then
                        ignore_list="$line"
                    else
                        ignore_list="$ignore_list|$line"
                    fi
                done < "$TPLT_REPO/.tpltignore"
            fi
            
            # Default ignores if empty
            [[ -z "$ignore_list" ]] && ignore_list=".git|.idea"

            # --- Display Tree ---
            if command -v tree >/dev/null; then
                tree -d -L 3 -I "$ignore_list" "$TPLT_REPO"
            else
                # Fallback: Manual tree visualization using find+sed
                local grep_pattern=$(echo "$ignore_list" | sed 's/|/|/g')
                
                (
                    cd "$TPLT_REPO" || return
                    find . -maxdepth 3 -type d | \
                        sed 's|^\./||' | \
                        grep -vE "^($ignore_list)(/|$)" | \
                        grep -v "^\.$" | \
                        sort | \
                        while read -r path; do
                            # Count slashes to determine depth
                            local slashes="${path//[^\/]}"
                            local depth=${#slashes}
                            local indent=""
                            local i=0
                            while [ $i -lt $depth ]; do 
                                indent+="  "
                                i=$((i+1))
                            done
                            echo "${indent}|-- ${path##*/}"
                        done
                )
            fi
            ;;

        "create")
            local auto_yes=false
            local path_parts=()
            for arg in "$@"; do
                [[ "$arg" == "-y" ]] && auto_yes=true || path_parts+=("$arg")
            done
            local subpath=$(IFS=/; echo "${path_parts[*]}")
            [[ -z "$subpath" ]] && { echo "❌ Error: Specify a template path."; return 1; }

            local dest_dir="$TPLT_REPO/$subpath"
            
            # --- Check for nested templates ---
            local check_parent="$(dirname "$dest_dir")"
            while [[ "$check_parent" == "$TPLT_REPO"* && "$check_parent" != "$TPLT_REPO" ]]; do
                if [[ -d "$check_parent" ]]; then
                    # Check for any files (excluding .DS_Store or similar if needed, currently checking all)
                    if find "$check_parent" -maxdepth 1 -type f -not -name '.DS_Store' | grep -q .; then
                        local rel_parent="${check_parent#$TPLT_REPO/}"
                        echo "❌ Error: Parent folder '$rel_parent' contains files (it appears to be a template)."
                        echo "   You cannot create a template inside another template."
                        return 1
                    fi
                fi
                check_parent="$(dirname "$check_parent")"
            done
            # ----------------------------------

            # --- Check for .tpltignore ---
            local ignore_file=".tpltignore"
            local use_ignore_file=false
            if [[ -f "$ignore_file" ]]; then
                use_ignore_file=true
            elif [[ "$auto_yes" == false ]]; then
                 echo "⚠️  No .tpltignore file found in current directory."
                 echo "   All files (except .git) will be included in the template."
                 echo -n "Continue? [y/N]: "
                 read -r response < /dev/tty
                 if [[ ! "$response" =~ ^[Yy]$ ]]; then
                    echo "❌ Aborted."
                    return 1
                 fi
            fi
            # -----------------------------

            if [[ -d "$dest_dir" && "$auto_yes" == false ]]; then
                 echo "⚠️  Template at '$subpath' already exists."
                 echo -n "Overwrite? [y/N]: "
                 read -r response < /dev/tty
                 if [[ ! "$response" =~ ^[Yy]$ ]]; then
                    echo "❌ Aborted."
                    return 1
                 fi
            fi

            mkdir -p "$dest_dir"
            
            echo "📦 Copying current directory to template '$subpath'..."
            # Use rsync to exclude .git and other junk safely
            if command -v rsync >/dev/null; then
                local rsync_opts=(-av --exclude='.git' --exclude='.tpltignore' --exclude='.DS_Store' --exclude='node_modules' --exclude='build' --exclude='dist')
                local clean_ignore=""
                
                if [[ "$use_ignore_file" == true ]]; then
                    # Sanitize ignore file (strip trailing whitespace/CR)
                    clean_ignore=$(mktemp)
                    sed 's/[[:space:]]*$//' "$ignore_file" > "$clean_ignore"
                    # Ensure strict newline at EOF for rsync
                    if [ -n "$(tail -c 1 "$clean_ignore")" ]; then
                        echo "" >> "$clean_ignore"
                    fi
                    rsync_opts+=(--exclude-from="$clean_ignore")
                fi
                
                # Add --delete to remove files in dest that are not in src
                # Add --delete-excluded to remove files in dest that match exclude patterns (e.g. added to .tpltignore later)
                rsync_opts+=(--delete --delete-excluded)

                rsync "${rsync_opts[@]}" . "$dest_dir/" >/dev/null
                
                # Cleanup temp file
                [[ -n "$clean_ignore" && -f "$clean_ignore" ]] && rm "$clean_ignore"
            else
                # Fallback: simple cp, but might include junk. 
                # To ensure we delete previous files (like rsync --delete),
                # we must clear the directory first if we are overwriting.
                # NOTE: We only assume we are safe to delete because we are in TPLT_REPO
                # and checked for nested templates/git repos above.
                if [[ -d "$dest_dir" ]]; then
                    rm -rf "$dest_dir"
                    mkdir -p "$dest_dir"
                fi

                # We try to strict exclude .git by not copying it directly
                # dotglob needed to match .files
                shopt -s dotglob 2>/dev/null || setopt dotglob 2>/dev/null
                for f in *; do
                    [[ "$f" == ".git" ]] && continue
                    [[ "$f" == ".tpltignore" ]] && continue
                    cp -R "$f" "$dest_dir/"
                done
                shopt -u dotglob 2>/dev/null || unsetopt dotglob 2>/dev/null
            fi

            echo "🚀 Pushing to git..."
            (
                cd "$TPLT_REPO" || return
                git add .
                git commit -m "Add template: $subpath"
                git push
            )
            echo "✅ Template creation complete!"
            ;;

        "delete")
            local auto_yes=false
            local path_parts=()
            for arg in "$@"; do
                [[ "$arg" == "-y" ]] && auto_yes=true || path_parts+=("$arg")
            done
            local subpath=$(IFS=/; echo "${path_parts[*]}")
            [[ -z "$subpath" ]] && { echo "❌ Error: Specify a template path to delete."; return 1; }

            local target_dir="$TPLT_REPO/$subpath"
            
            if [[ ! -d "$target_dir" ]]; then
                echo "❌ Error: Template '$subpath' does not exist."
                return 1
            fi

            # SAFEGUARD: Prevent deleting root
            # Resolve absolute paths to handle '.', '..', and trailing slashes correctly
            local abs_target="$(cd "$target_dir" && pwd)"
            local abs_repo="$(cd "$TPLT_REPO" && pwd)"

            if [[ "$abs_target" == "$abs_repo" || "$abs_target" == "/" ]]; then
                echo "❌ Error: Cannot delete the root repository."
                return 1
            fi

            if [[ "$auto_yes" == false ]]; then
                echo "⚠️  You are about to PERMANENTLY DELETE: $subpath"
                echo -n "Are you sure? [y/N]: "
                read -r response < /dev/tty
                if [[ ! "$response" =~ ^[Yy]$ ]]; then
                    echo "❌ Aborted."
                    return 1
                fi
            fi

            echo "🔥 Deleting template '$subpath'..."
            rm -rf "$target_dir"

            echo "🚀 Pushing deletion to git..."
            (
                cd "$TPLT_REPO" || return
                git add .
                git commit -m "Delete template: $subpath"
                git push
            )
            echo "✅ Template deleted successfully!"
            ;;

        "sync")
            _tplt_sync && echo "✅ Repository is up to date."
            ;;

        "help"|*)
            echo "Usage: tplt <command> [args]"
            echo ""
            echo "Commands:"
            echo "  add <path...> [-y]       Add template from <path>. Use -y to overwrite."
            echo "  create <path...> [-y]    Create a new template (-y to overwrite)."
            echo "  delete <path...> [-y]    Delete values template (-y to confirm)."
            echo "  list                     List available templates (tree view)."
            echo "  sync                     Pull latest changes from git."
            echo "  help                     Show this help message."
            ;;
    esac
}

# ==============================================================================
# Autocompletion Logic
# ==============================================================================

if [ -n "$ZSH_VERSION" ]; then
    if ! command -v compdef >/dev/null; then
        autoload -Uz compinit && compinit
    fi

    # Wrapped in eval to prevent Bash parsing errors on Zsh syntax
    eval '
    _tplt_completion() {
        local state
        local context_path=""
        
        _arguments \
            "1: :->command" \
            "*: :->args"

        case $state in
            command)
                _values "command" "add" "create" "delete" "list" "sync"
                ;;
            args)
                if [[ ${words[2]} == "add" || ${words[2]} == "create" || ${words[2]} == "delete" ]]; then
                    # Build path from previous arguments
                    local i
                    for ((i=3; i < CURRENT; i++)); do
                        if [[ ${words[i]} != -* ]]; then
                            context_path="${context_path}${words[i]}/"
                        fi
                    done
                    
                    # Find directories manually to ensure no trailing slash
                    local -a subdirs
                    # Zsh glob: (/N:t) = dirs only, null glob, tail
                    subdirs=( "$TPLT_REPO/$context_path"*(/N:t) )
                    
                    if (( ${#subdirs} )); then
                        _wanted directories expl "template folder" compadd -a subdirs
                    fi
                fi
                ;;
        esac
    }
    '
    compdef _tplt_completion tplt

elif [ -n "$BASH_VERSION" ]; then
    _tplt_completion() {
        local cur=${COMP_WORDS[COMP_CWORD]}
        local prev=${COMP_WORDS[COMP_CWORD-1]}
        
        # 1. Complete commands
        if [[ $COMP_CWORD -eq 1 ]]; then
             COMPREPLY=( $(compgen -W "add create delete list sync" -- "$cur") )
             return
        fi

        # 2. Check if we are in "add/create/delete" mode
        local cmd_idx=-1
        for ((i=1; i < COMP_CWORD; i++)); do
            if [[ ${COMP_WORDS[i]} == "add" || ${COMP_WORDS[i]} == "create" || ${COMP_WORDS[i]} == "delete" ]]; then
                cmd_idx=$i
                break
            fi
        done

        if [[ $cmd_idx -ne -1 ]]; then
            # Reconstruct path from args
            local search_path=""
            for ((i=cmd_idx+1; i < COMP_CWORD; i++)); do
                 if [[ ! ${COMP_WORDS[i]} =~ ^- ]]; then
                    search_path="${search_path}${COMP_WORDS[i]}/"
                 fi
            done
            
            local full_search_path="$TPLT_REPO/$search_path"
            
            if [[ -d "$full_search_path" ]]; then
                # List dirs and strip trailing slashes
                local entries=$(cd "$full_search_path" && compgen -d -- "$cur")
                COMPREPLY=( $(echo "$entries" | while read -r line; do echo "${line%/}"; done) )
            fi
        fi
    }
    complete -o nospace -F _tplt_completion tplt
fi