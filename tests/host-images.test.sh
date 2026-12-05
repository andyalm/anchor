#!/usr/bin/env bash
# Functional test for scripts/host-images.sh and lib/attachments.sh: the local
# images a body embeds are made ready to publish with it, with no web-UI step on
# either forge (FORGE-14). On GitHub each reference becomes the file's absolute
# path and comes back as an ATTACH line for `gh --attach`; on GitLab each image
# is uploaded with `--form` and its reference rewritten to the url.
#
# Drives the real script against stub `gh` / `glab` binaries that log each call.
set -euo pipefail

export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
host_sh="$here/../scripts/host-images.sh"

fail() { echo "FAIL: $*" >&2; exit 1; }
ok()   { echo "ok - $*"; }
key()  { sed -n "s/^$2=//p" <<<"$1"; }
keys() { sed -n "s/^$2=//p" <<<"$1" | paste -sd '|' -; }

work="$(mktemp -d "${TMPDIR:-/tmp}/anchor-host-images-test.XXXXXX")"
trap 'rm -rf "$work"' EXIT
work="$(cd "$work" && pwd -P)"

bin="$work/bin"
mkdir -p "$bin"
export CALL_LOG="$work/calls.log"

cat > "$bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh %s\n' "$*" >> "$CALL_LOG"
[[ "$1" == --version ]] && { echo "gh version ${GH_VERSION:-2.104.0} (2026-11-12)"; exit 0; }
echo "stub: unhandled: $*" >&2; exit 1
EOF
cat > "$bin/glab" <<'EOF'
#!/usr/bin/env bash
printf 'glab %s\n' "$*" >> "$CALL_LOG"
case "$*" in
  "api projects/:fullpath") echo '{"id":16529}' ;;
  "api --method POST projects/16529/uploads --form file=@"*)
    all="$*"; f=${all##*file=@}
    [[ -f "$f" ]] || { echo "stub: no such file $f" >&2; exit 1; }
    [[ -z "${GL_UPLOAD_FAIL:-}" ]] || { echo "403 Forbidden" >&2; exit 1; }
    printf '{"url":"/uploads/h/%s"}\n' "$(basename "$f")" ;;
  *) echo "stub: unhandled: $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$bin/gh" "$bin/glab"
export PATH="$bin:$PATH"

make_repo() {
  local repo="$work/repos/$2"
  git init --quiet -b main "$repo"
  git -C "$repo" remote add origin "https://$1/acme/$2.git"
  echo "$repo"
}
gh_repo=$(make_repo github.com widget)
gl_repo=$(make_repo gitlab.com proj)

shots="$work/shots"
mkdir -p "$shots"
printf 'one' > "$shots/after.png"
printf 'two' > "$shots/Screen Shot.png"
body="$work/body.md"
write_body() {
  cat > "$body" <<EOF
Context.

![After](after.png)

![Shot](<$shots/Screen Shot.png>)

![Again]($shots/after.png)

<img src="after.png" width="400">

![Elsewhere](https://example.com/a.png) ![Up](/uploads/abc/up.png)
EOF
}

# --- GitHub: absolute paths in the body, one ATTACH per image ----------------
write_body
: > "$CALL_LOG"
out=$(bash "$host_sh" "$body" --ref-dir "$shots" --repo "$gh_repo")
[[ "$(key "$out" IMAGES)" == 2 ]] || fail "two distinct files: $out"
[[ "$(keys "$out" ATTACH)" == "$shots/after.png|$shots/Screen Shot.png" ]] \
  || fail "one ATTACH per file, in order, however many references name it (gh refuses a file twice): $out"
grep -qF "![Again]($shots/after.png)" "$body" || fail "every reference to a file names it the same way: $(cat "$body")"
grep -qF "![After]($shots/after.png)" "$body" || fail "a relative path resolves against --ref-dir: $(cat "$body")"
grep -qF "![Shot](<$shots/Screen Shot.png>)" "$body" || fail "a path with a space keeps its angle brackets: $(cat "$body")"
grep -qF "<img src=\"$shots/after.png\" width=\"400\">" "$body" || fail "an img src is rewritten too: $(cat "$body")"
grep -qF '![Elsewhere](https://example.com/a.png) ![Up](/uploads/abc/up.png)' "$body" || fail "hosted images are left alone: $(cat "$body")"
! grep -q 'glab' "$CALL_LOG" || fail "GitHub uploads nothing itself; gh --attach does: $(cat "$CALL_LOG")"
ok "github: each local image comes back as an ATTACH, referenced by its absolute path"

write_body
status=0; out=$(GH_VERSION=2.98.0 bash "$host_sh" "$body" --ref-dir "$shots" --repo "$gh_repo") || status=$?
[[ $status -eq 1 && "$(key "$out" IMAGE_ERROR)" == *"gh 2.99.0 or later"*2.98.0* ]] || fail "an old gh should say what to upgrade: $status $out"
grep -qF '![After](after.png)' "$body" || fail "a refused body is left as it was: $(cat "$body")"
ok "github: a gh older than 2.99.0 is named, and the body is left alone"

# --- GitLab: each image uploaded and its reference rewritten ------------------
write_body
: > "$CALL_LOG"
out=$(bash "$host_sh" "$body" --ref-dir "$shots" --repo "$gl_repo")
[[ "$(key "$out" IMAGES)" == 2 && -z "$(key "$out" ATTACH)" ]] || fail "gitlab hosts the images itself: $out"
[[ $(grep -c 'uploads --form' "$CALL_LOG") -eq 2 ]] || fail "gitlab uploads each file once: $(cat "$CALL_LOG")"
grep -qF "glab api --method POST projects/16529/uploads --form file=@$shots/Screen Shot.png" "$CALL_LOG" \
  || fail "gitlab uploads with --form by numeric id: $(cat "$CALL_LOG")"
for want in '![After](/uploads/h/after.png)' '![Shot](</uploads/h/Screen Shot.png>)' '![Again](/uploads/h/after.png)' '<img src="/uploads/h/after.png"'; do
  grep -qF "$want" "$body" || fail "gitlab references become upload urls ($want): $(cat "$body")"
done
ok "gitlab: each image is uploaded and its reference rewritten"

write_body
status=0; out=$(GL_UPLOAD_FAIL=1 bash "$host_sh" "$body" --ref-dir "$shots" --repo "$gl_repo") || status=$?
[[ $status -eq 1 && "$(key "$out" IMAGE_ERROR)" == *"could not upload"*403* ]] || fail "a failed upload says why: $status $out"
grep -qF '![After](after.png)' "$body" || fail "a failed upload leaves the body as it was: $(cat "$body")"
ok "gitlab: a failed upload leaves the body untouched"

# --- Neither forge: a reference to no file stops before any upload -------------
printf '![A](%s)\n![B](missing.png)\n' "$shots/after.png" > "$body"
: > "$CALL_LOG"
status=0; out=$(bash "$host_sh" "$body" --repo "$gl_repo") || status=$?
[[ $status -eq 1 && "$(key "$out" IMAGE_ERROR)" == *missing.png*broken* ]] || fail "a reference to no file should stop: $status $out"
! grep -q 'uploads' "$CALL_LOG" || fail "nothing uploads before every reference resolves: $(cat "$CALL_LOG")"

printf 'KEY=secret\n' > "$shots/.env"
printf '![A](%s)\n![B](.env)\n' "$shots/after.png" > "$body"
: > "$CALL_LOG"
status=0; out=$(bash "$host_sh" "$body" --ref-dir "$shots" --repo "$gl_repo") || status=$?
[[ $status -eq 1 && "$(key "$out" IMAGE_ERROR)" == *.env*"not an image"* ]] || fail "a file that isn't an image should stop: $status $out"
! grep -q 'uploads' "$CALL_LOG" || fail "nothing uploads when a reference isn't an image: $(cat "$CALL_LOG")"

cat > "$body" <<'EOF'
No local images. ![x](https://example.com/x.png)

A quoted one, `![probe](/abs/path/probe.png)`, and ``![two](gone.png)``.

```markdown
![fenced](also-gone.png)
```
EOF
: > "$CALL_LOG"
out=$(bash "$host_sh" "$body" --repo "$gh_repo")
[[ "$(key "$out" IMAGES)" == 0 && ! -s "$CALL_LOG" ]] || fail "a body with no local image needs nothing, and quoted code embeds none: $out $(cat "$CALL_LOG")"
# shellcheck disable=SC2016  # literal markdown backticks
grep -qF '`![probe](/abs/path/probe.png)`' "$body" || fail "a quoted reference is left as written: $(cat "$body")"
ok "a reference to no file stops before any upload; quoted code and hosted images make no call"

status=0; bash "$host_sh" >/dev/null 2>&1 || status=$?
[[ $status -eq 64 ]] || fail "no body file is a usage error: $status"
ok "usage errors exit 64"
