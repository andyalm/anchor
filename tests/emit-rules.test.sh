#!/usr/bin/env bash
# Guards hooks/emit-rules.sh, the SessionStart hook that injects rules/*.md.
# Each rule carries `trigger: always_on` frontmatter for harnesses that load
# rules/ natively (Antigravity); Claude Code must see the rule's body alone,
# with ${CLAUDE_PLUGIN_ROOT} expanded (RULE-01).

set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$here/.."

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "ok - $*"; }

# Every shipped rule opens with the frontmatter Antigravity requires.
for f in "$root"/rules/*.md; do
  if [ "$(sed -n 1p "$f")" != "---" ] || ! grep -qx 'trigger: always_on' "$f"; then
    fail "$(basename "$f") should open with trigger: always_on frontmatter"
  fi
done
ok "every rule opens with trigger: always_on frontmatter"

# The shipped rules emit with no frontmatter and their placeholders expanded.
out=$(CLAUDE_PLUGIN_ROOT="$root" bash "$root/hooks/emit-rules.sh")
! grep -qx 'trigger: always_on' <<<"$out" || fail "frontmatter leaked into the injected text"
! grep -qF "\${CLAUDE_PLUGIN_ROOT}" <<<"$out" || fail "a placeholder was left unexpanded"
for f in "$root"/rules/*.md; do
  heading=$(grep -m1 '^# ' "$f")
  grep -qxF "$heading" <<<"$out" || fail "$(basename "$f")'s heading missing from the injected text"
done
ok "shipped rules emit their bodies, frontmatter dropped, placeholders expanded"

# A fixture: frontmatter and the blank line after it are dropped; a rule with
# none, and a body's own --- rule, pass through as written.
plugin=$(mktemp -d)
trap 'rm -rf "$plugin"' EXIT
mkdir -p "$plugin/rules"
printf -- '---\ntrigger: always_on\n---\n\n# With\n\nbody\n\n---\n\nafter a rule\n' > "$plugin/rules/a.md"
printf -- "# Without\n\nsee \${CLAUDE_PLUGIN_ROOT}/x\n" > "$plugin/rules/b.md"
out=$(CLAUDE_PLUGIN_ROOT="$plugin" bash "$root/hooks/emit-rules.sh")
expected=$(printf -- '# Ambient rules from the anchor plugin\n\n# With\n\nbody\n\n---\n\nafter a rule\n\n# Without\n\nsee %s/x\n' "$plugin")
[ "$out" = "$expected" ] || fail "fixture output differs:
--- expected
$expected
--- got
$out"
ok "frontmatter and its trailing blank line drop; bodies and their own --- pass through"
