#!/usr/bin/env bash
# Can the signed-in user set an issue's or a CR's assignee, labels, and
# milestone on this project?
#
# Both forges let anyone who can see a project file an issue in it, and open a
# CR from a fork, but only someone with triage access set that metadata. `gh`
# fails a create over a refused assignee after the issue or PR already exists
# (`ReplaceActorsForAssignable`), so a contributor's write lands and is then
# reported as an error. A skill asks here first and leaves the metadata flags
# off when the answer is no.
#
# Why a script (not skill prose): the permission is a fact each forge reports
# in its own shape, and the threshold that reads as "can triage" has one right
# answer per forge.
#
#   GitHub  viewerPermission of TRIAGE, WRITE, MAINTAIN, or ADMIN, for an
#           issue and a PR alike
#   GitLab  on an issue, an access level of Planner (15) or above; on an MR,
#           Developer (30) or above, since the author of an MR from outside
#           the project can edit it but not its assignees, labels, or
#           milestone. The level is the project's own or the one inherited
#           from its group; a project the user isn't a member of reports
#           neither, and reads as no
#
# --kind says which of the two is being written, and defaults to issue.
#
# Output lines (KEY=value, read from stdout):
#   RESOLVED_VIA=<repo|cwd>
#   FORGE=<github|gitlab>
#   TRIAGE_ACCESS=<what the forge reported: READ, WRITE, …, or 0-50; empty when
#                  it reported nothing>
#   CAN_TRIAGE=<1|0|unknown>   unknown == the permission couldn't be read; the
#                              caller writes as it would with 1, and a refusal
#                              from the forge says the rest
#
# The read failing is not an error: the block still lands with
# CAN_TRIAGE=unknown, and TRIAGE_NOTE carries what the CLI said. Exit 64 is a
# usage error.
#
# Usage:
#   forge-triage.sh                                   # origin's project, an issue
#   forge-triage.sh --kind cr                         # origin's project, a CR
#   forge-triage.sh --forge github --project owner/repo
#   forge-triage.sh --forge gitlab --project group/sub/project --host gitlab.example.com
#   forge-triage.sh --repo /path/to/checkout

set -euo pipefail

# shellcheck source=lib/resolve-context.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/resolve-context.sh"
# shellcheck source=lib/forge-url.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/forge-url.sh"

CTX_REPO=""
forge=""
project=""
host=""
kind=issue

while [[ $# -gt 0 ]]; do
  case "$1" in
    --forge)   forge="${2:-}";   shift 2 ;;
    --project) project="${2:-}"; shift 2 ;;
    --host)    host="${2:-}";    shift 2 ;;
    --kind)    kind="${2:-}";    shift 2 ;;
    --repo)
      [[ -n "${2:-}" ]] || { echo "forge-triage.sh: --repo needs a path" >&2; exit 64; }
      CTX_REPO="$2"; shift 2 ;;
    *) echo "forge-triage.sh: unrecognized argument: $1" >&2; exit 64 ;;
  esac
done

case "$forge" in
  github|gitlab|"") ;;
  *) echo "forge-triage.sh: --forge must be github or gitlab, got: $forge" >&2; exit 64 ;;
esac

case "$kind" in
  issue) gitlab_floor=15 ;;
  cr)    gitlab_floor=30 ;;
  *) echo "forge-triage.sh: --kind must be issue or cr, got: $kind" >&2; exit 64 ;;
esac

ctx_resolve_repo

if [[ -z "$forge" ]]; then
  forge=$(anchor_forge_of_origin)
  [[ "$forge" != none ]] \
    || { echo "forge-triage.sh: origin is neither GitHub nor GitLab; pass --forge" >&2; exit 64; }
fi

echo "RESOLVED_VIA=$RESOLVED_VIA"
echo "FORGE=$forge"

access="" can=unknown note=""
case "$forge" in
  github)
    args=(--json viewerPermission)
    [[ -z "$project" ]] || args=("$project" "${args[@]}")
    if out=$(gh repo view "${args[@]}" 2>&1); then
      access=$(jq -r '.viewerPermission // empty' <<<"$out" 2>/dev/null || true)
      case "$access" in
        TRIAGE|WRITE|MAINTAIN|ADMIN) can=1 ;;
        READ)                        can=0 ;;
        *) note="GitHub reported no permission for this project" ;;
      esac
    else
      note="$out"
    fi
    ;;
  gitlab)
    path=":fullpath"
    [[ -z "$project" ]] || path=$(jq -rn --arg p "$project" '$p | @uri')
    args=("projects/$path")
    [[ -z "$host" ]] || args+=(--hostname "$host")
    if out=$(glab api "${args[@]}" 2>&1); then
      # The higher of the project's own level and the one inherited from its
      # group. Neither is set on a project the user isn't a member of, and
      # the whole object is null for a caller who isn't signed in.
      if access=$(jq -r '[.permissions.project_access.access_level,
                          .permissions.group_access.access_level]
                         | map(select(. != null)) | max // 0' <<<"$out" 2>/dev/null) \
         && [[ "$access" =~ ^[0-9]+$ ]]; then
        if [[ "$access" -ge "$gitlab_floor" ]]; then can=1; else can=0; fi
      else
        access=""
        note="GitLab's answer for this project could not be read"
      fi
    else
      note="$out"
    fi
    ;;
esac

echo "TRIAGE_ACCESS=$access"
echo "CAN_TRIAGE=$can"
[[ -z "$note" ]] || echo "TRIAGE_NOTE=${note//$'\n'/ }"
