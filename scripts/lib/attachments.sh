#!/usr/bin/env bash
# Host the local images a markdown body embeds, so a write lands with working
# images and no step in the web UI (FORGE-14).
#
# Sourced, not executed. Each forge hosts an image its own way:
#
#   GitHub  `gh` 2.99.0+ takes `--attach <file>` on `pr create|edit|comment` and
#           `issue create|edit|comment`. It uploads the file to the same
#           user-attachments store the browser's drag-and-drop uses, and rewrites
#           the body's reference to it in place. So this rewrites each reference
#           to the file's absolute path (gh resolves a relative one against the
#           body file's directory, and the body a caller writes is often a copy
#           in another one) and hands back the `--attach` flags.
#   GitLab  POST projects/<id>/uploads, multipart (`--form`, never `-F`, which
#           string-encodes the file), returns a project-relative url, which this
#           writes into the body in place of the local path.
#
# What counts as a local image: the target of `![alt](path)`,
# `![alt](<path with spaces>)`, or `<img src="path">` that isn't a url
# (`scheme://`, `data:`) or a GitLab `/uploads/` or `/-/project/` path. A
# relative one resolves against <ref-dir>, then the working directory, as gh
# resolves one. A target
# that names no file fails the whole call before anything uploads: written as it
# stands, it ships as a broken image. So does a file that isn't an image or a
# video by its extension, since publishing it is not what an image reference
# asks for. A reference inside a code span or a fenced
# code block is text the body quotes, not an image it shows, so it's skipped.
#
#   anchor_host_body_images <forge> <body-file> [<ref-dir>]
#     Rewrites <body-file> in place; pass a copy of anything the author approved.
#     Sets ANCHOR_ATTACH_ARGS (GitHub: `--attach <abs>` per image, else empty)
#     and ANCHOR_IMAGES (how many distinct local files the body embeds; two
#     references to one file upload it once, and gh refuses a file attached twice).
#     On failure prints one line saying why and returns 1, <body-file> untouched.

# The minimum gh that has --attach.
ANCHOR_GH_ATTACH_MIN=2.99.0

# The body with its code left out: fenced blocks (``` or ~~~) whole, and
# inline code spans (single or double backticks).
anchor_body_prose() {
  # The backticks are literal markdown, not command substitution.
  # shellcheck disable=SC2016
  awk '
    /^[[:space:]]*(```|~~~)/ { fenced = !fenced; next }
    !fenced
  ' "$1" | sed -e 's/``[^`]*``//g' -e 's/`[^`]*`//g'
}

# Each embedded image target once, in order of first appearance.
anchor_body_image_refs() {
  local prose
  prose=$(anchor_body_prose "$1")
  {
    grep -oE '!\[[^]]*\]\((<[^>]+>|[^)< ]+)' <<<"$prose" | sed -E 's/^!\[[^]]*\]\(//' || true
    grep -oE '<img[^>]*src="[^"]+"' <<<"$prose" | sed -E 's/.*src="([^"]+)"$/\1/' || true
  } | awk '!seen[$0]++'
}

# 0 when gh's version is at least $ANCHOR_GH_ATTACH_MIN.
anchor_gh_has_attach() {
  local have
  have=$(gh --version 2>/dev/null | sed -nE '1s/^gh version ([0-9]+\.[0-9]+\.[0-9]+).*/\1/p')
  [[ -n "$have" ]] || return 1
  [[ "$(printf '%s\n%s\n' "$ANCHOR_GH_ATTACH_MIN" "$have" | sort -t. -k1,1n -k2,2n -k3,3n | head -n 1)" == "$ANCHOR_GH_ATTACH_MIN" ]]
}

anchor_host_body_images() {
  local forge=$1 body=$2 ref_dir=${3:-} ref inner path candidate i j url out project_id content
  local refs=() ref_file=() paths=()
  ANCHOR_ATTACH_ARGS=()
  ANCHOR_IMAGES=0
  [[ -n "$ref_dir" ]] || ref_dir=$(dirname "$body")

  while IFS= read -r ref; do
    [[ -n "$ref" ]] || continue
    case "$ref" in *://*|data:*|/uploads/*|/-/project/*) continue ;; esac
    inner=$ref
    [[ "$ref" != \<*\> ]] || { inner=${ref#<}; inner=${inner%>}; }
    path=""
    for candidate in "$inner" "$ref_dir/$inner" "$PWD/$inner"; do
      case "$candidate" in /*) ;; *) continue ;; esac
      if [[ -f "$candidate" ]]; then path=$candidate; break; fi
    done
    if [[ -z "$path" ]]; then
      printf 'the body embeds %s, which is neither a url nor a file here, so it would ship as a broken image\n' "$ref"
      return 1
    fi
    path="$(cd "$(dirname "$path")" && pwd -P)/$(basename "$path")"
    case "$(tr '[:upper:]' '[:lower:]' <<<"$path")" in
      *.png|*.jpg|*.jpeg|*.gif|*.webp|*.svg|*.mp4|*.mov) ;;
      *) printf 'the body embeds %s, which is not an image, so it was not uploaded\n' "$ref"; return 1 ;;
    esac
    refs+=("$ref")
    j=""
    for i in "${!paths[@]}"; do [[ "${paths[i]}" != "$path" ]] || { j=$i; break; }; done
    [[ -n "$j" ]] || { j=${#paths[@]}; paths+=("$path"); }
    ref_file+=("$j")
  done < <(anchor_body_image_refs "$body")
  ANCHOR_IMAGES=${#paths[@]}
  [[ $ANCHOR_IMAGES -gt 0 ]] || return 0

  local urls=()
  case "$forge" in
    github)
      if ! anchor_gh_has_attach; then
        printf 'the body embeds local images, and uploading them needs gh %s or later (gh --version: %s); upgrade gh\n' \
          "$ANCHOR_GH_ATTACH_MIN" "$(gh --version 2>/dev/null | head -n 1)"
        return 1
      fi
      for i in "${!paths[@]}"; do
        urls+=("${paths[i]}")
        ANCHOR_ATTACH_ARGS+=(--attach "${paths[i]}")
      done
      ;;
    gitlab)
      out=$(glab api "projects/:fullpath" 2>&1) || { printf 'could not read the project to upload images to: %s\n' "${out//$'\n'/ }"; return 1; }
      project_id=$(jq -r '.id // empty' <<<"$out")
      [[ -n "$project_id" ]] || { printf 'the project has no id to upload images to\n'; return 1; }
      for i in "${!paths[@]}"; do
        out=$(glab api --method POST "projects/$project_id/uploads" --form "file=@${paths[i]}" 2>&1) \
          || { printf 'could not upload %s: %s\n' "${paths[i]}" "${out//$'\n'/ }"; return 1; }
        url=$(jq -r '.url // empty' <<<"$out")
        [[ -n "$url" ]] || { printf 'uploading %s returned no url\n' "${paths[i]}"; return 1; }
        urls+=("$url")
      done
      ;;
    *) printf 'origin is neither GitHub nor GitLab, so there is nowhere to upload images\n'; return 1 ;;
  esac

  # The url (or gh's absolute path) for each reference. A path is replaced only
  # as a whole link target, so `a.png` can't match inside `aa.png`.
  content=$(cat "$body"; printf x)
  content=${content%x}
  # A link target with a space is a link only in angle brackets.
  local target
  for i in "${!refs[@]}"; do
    ref=${refs[i]} url=${urls[${ref_file[i]}]}
    target=$url
    [[ "$url" != *" "* ]] || target="<$url>"
    content=${content//"]($ref)"/"]($target)"}
    content=${content//"]($ref "/"]($target "}
    content=${content//"src=\"$ref\""/"src=\"$url\""}
  done
  printf '%s' "$content" > "$body"
}
