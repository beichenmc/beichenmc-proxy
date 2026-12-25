#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

fail() { printf 'check-eula: %s\n' "$1" >&2; exit 1; }
grep -Fxq 'MIT License' LICENSE &&
    grep -Fxq 'Copyright (c) 2026 BeichenMC Contributors' LICENSE || fail 'missing MIT notice'
identity='hensito701 <252198132+hensito701@users.noreply.github.com>'
for role in AUTHOR COMMITTER; do
    who=$(git var "GIT_${role}_IDENT")
    [[ $who == "$identity "* ]] || fail "unexpected $role identity"
done
if git rev-parse --verify -q HEAD >/dev/null; then
    history=$(git log --format='%an <%ae>%n%cn <%ce>')
    if grep -Fvxq "$identity" <<<"$history"; then fail 'unexpected historical identity'; fi
fi

# Include candidate files on the first commit, not only what is already in the index.
paths=$(mktemp)
trap 'rm -f -- "$paths"' EXIT
git ls-files --cached --others --exclude-standard -z >"$paths"
while IFS= read -r -d '' path; do
    case "/${path,,}/" in
        */vanilla-data/*|*/.vanilla*/*|*/en_us.json/*|*/eula.txt/*|*.bin.zlib/*|*.jar/*|*.class/*|*.nbt/*|*.mca/*|*.mcmeta/*|*.ogg/*|*/server-icon.png/*)
            fail "runtime asset: $path" ;;
        */.env/*|*/.env.*/*|*.key/*|*.pem/*|*.secret/*|*.p12/*|*.rs/*|*.wasm/*|*/cargo.toml/*)
            fail "private or foreign build input: $path" ;;
    esac
    [[ -f $path && ! -L $path && $path != tools/check-eula.sh ]] || continue
    if grep -Eiq 'espec[t]ral|/home/[^/]+/|[[:alnum:]_-]+\.ts\.net|-----BEGIN [A-Z ]*PRIVATE KEY-----' -- "$path"; then
        fail "private reference: $path"
    fi
    if [[ $path == *.blood ]] && grep -Eq 'std[.]crypto|pkg/tls|name:[[:space:]]*"(tls|jwt)([.]|")' -- "$path"; then
        fail "unapproved cryptography: $path"
    fi
done <"$paths"
printf '%s\n' 'ok: license, contributor identity and source hygiene'
