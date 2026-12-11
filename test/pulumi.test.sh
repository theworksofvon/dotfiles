#!/usr/bin/env bash
# bin/pulumi hands each invocation the token of the account that owns the
# directory: work under ~/src/costmine, personal everywhere else.
set -u
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SHIM="$ROOT/bin/pulumi"
pass=0; fail=0

SCRATCH=$(cd "$(mktemp -d)" && pwd -P)
trap 'rm -rf "$SCRATCH"' EXIT

# A fake pulumi that reports the token it got, and a fake Keychain.
mkdir -p "$SCRATCH/fakebin" "$SCRATCH/home/src/costmine/infra" "$SCRATCH/home/src/theworksofvon/app" "$SCRATCH/home/src/ek-labs/app"
cat >"$SCRATCH/fakebin/pulumi" <<'SH'
#!/bin/sh
echo "${PULUMI_ACCESS_TOKEN:-stored}"
SH
cat >"$SCRATCH/fakebin/security" <<'SH'
#!/bin/sh
for a; do case $a in pulumi-work|pulumi-personal) svc=$a ;; esac; done
case " $KEYCHAIN " in *" $svc "*) echo "token-$svc" ;; *) exit 44 ;; esac
SH
chmod +x "$SCRATCH/fakebin/pulumi" "$SCRATCH/fakebin/security"

# check <label> <dir under home> <keychain entries> <expected output> [args...]
check() {
  local label=$1 dir=$2 keychain=$3 want=$4 got
  shift 4
  got=$(cd "$SCRATCH/home/$dir" && HOME="$SCRATCH/home" KEYCHAIN="$keychain" \
    PATH="$ROOT/bin:$SCRATCH/fakebin:/usr/bin:/bin" env -u PULUMI_ACCESS_TOKEN "$SHIM" "$@")
  if [ "$got" = "$want" ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL $label: got '$got', want '$want'"; fi
}

both="pulumi-work pulumi-personal"
check "work tree uses the work token"            src/costmine/infra     "$both" token-pulumi-work whoami
check "personal repo uses the personal token"    src/theworksofvon/app  "$both" token-pulumi-personal whoami
check "ek-labs repo uses the personal token"     src/ek-labs/app        "$both" token-pulumi-personal whoami
check "outside src uses the personal token"      .                      "$both" token-pulumi-personal whoami
check "missing token falls back to stored login" src/costmine/infra     "pulumi-personal" stored whoami
check "login passes straight through"            src/costmine/infra     "$both" stored login

got=$(cd "$SCRATCH/home/src/costmine/infra" && HOME="$SCRATCH/home" KEYCHAIN="$both" \
  PATH="$ROOT/bin:$SCRATCH/fakebin:/usr/bin:/bin" PULUMI_ACCESS_TOKEN=explicit "$SHIM" whoami)
if [ "$got" = explicit ]; then pass=$((pass+1)); else fail=$((fail+1)); echo "FAIL explicit token wins: got '$got'"; fi

echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]
