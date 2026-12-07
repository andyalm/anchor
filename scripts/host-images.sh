#!/usr/bin/env bash
# Get a markdown body's local images ready to publish with it, for a write a
# skill runs itself (an issue create or edit, a comment) rather than through
# prepare-review.sh, which does this inside its own writes (FORGE-14).
#
# One interface over the two forges' image uploads, not a fallback for either.
# Each forge's own CLI does the upload, and this hides how the two differ, so a
# skill runs one step on both:
#
#   GitHub  uploads nothing itself: `gh --attach` (2.99.0+) is the upload. This
#           rewrites each local reference to the file's absolute path, so gh can
#           match it whatever directory the body is written from, and prints
#           ATTACH=<path> per file. The skill passes each to its write as
#           `--attach <path>` (`gh issue create|edit|comment`,
#           `gh pr create|edit|comment`).
#   GitLab  `glab` has no --attach, so this uploads each image itself through
#           `glab api` (the project uploads endpoint) and rewrites the reference
#           to the url it returns. The skill's write needs nothing more.
#
# Why a script (not skill prose): which targets are local, what a relative one
# is relative to, and one upload per file have one right answer, which
# lib/attachments.sh holds for this and prepare-review.sh alike.
#
# Rewrites <body-file> in place, so hand it the file about to be written. A
# relative reference resolves against --ref-dir (default: the body's own
# directory), then the working directory.
#
# Output lines (KEY=value, read from stdout):
#   RESOLVED_VIA=<repo|cwd>
#   IMAGES=<n>            local images found; 0 means write the body as it is
#   ATTACH=<path>         GitHub: one per image, in order
#   IMAGE_ERROR=<message> nothing was rewritten and nothing should be written
#
# Exit codes: 0 ready · 1 a reference names no file, gh is too old, or an upload
# failed · 64 usage error
#
# Usage:
#   host-images.sh <body-file> [--ref-dir <dir>] [--repo <path>]

set -euo pipefail

# shellcheck source=lib/resolve-context.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/resolve-context.sh"
# shellcheck source=lib/forge-url.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/forge-url.sh"
# shellcheck source=lib/tmpfile.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/tmpfile.sh"
# shellcheck source=lib/attachments.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/attachments.sh"

CTX_REPO=""
body=""
ref_dir=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --ref-dir) ref_dir="${2:?--ref-dir needs a directory}"; shift 2 ;;
    --repo)    CTX_REPO="${2:?--repo needs a path}"; shift 2 ;;
    -*)        echo "host-images.sh: unknown argument: $1" >&2; exit 64 ;;
    *)         [[ -z "$body" ]] || { echo "host-images.sh: one body file at a time" >&2; exit 64; }
               body=$1; shift ;;
  esac
done
[[ -n "$body" ]] || { echo "host-images.sh: name the body file" >&2; exit 64; }

# Absolute before --repo moves the working directory.
case "$body" in /*) ;; *) body="$PWD/$body" ;; esac
[[ -z "$ref_dir" || "$ref_dir" == /* ]] || ref_dir="$PWD/$ref_dir"
[[ -n "$ref_dir" ]] || ref_dir=$(dirname "$body")
[[ -f "$body" ]] || { echo "IMAGE_ERROR=no such body file: $body"; exit 1; }

ctx_resolve_repo
echo "RESOLVED_VIA=$RESOLVED_VIA"

err="$(anchor_tmpfile host-images-err txt)"
if ! anchor_host_body_images "$(anchor_forge_of_origin)" "$body" "$ref_dir" > "$err"; then
  echo "IMAGE_ERROR=$(cat "$err")"
  rm -f "$err"
  exit 1
fi
rm -f "$err"

for ((i = 1; i < ${#ANCHOR_ATTACH_ARGS[@]}; i += 2)); do
  echo "ATTACH=${ANCHOR_ATTACH_ARGS[i]}"
done
echo "IMAGES=$ANCHOR_IMAGES"
