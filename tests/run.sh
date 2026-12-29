#!/usr/bin/env bash
# End-to-end tests for scripts/gf.sh with the installed git-flow-next, in throwaway
# repositories. Scenarios are independent and run in parallel.
# usage: tests/run.sh [scenario...]
set -uo pipefail
GF=$(cd "$(dirname "$0")/.." && pwd)/scripts/gf.sh
ROOT=$(mktemp -d); trap 'rm -rf "$ROOT"' EXIT
export GIT_CONFIG_GLOBAL=$ROOT/gitconfig GIT_CONFIG_NOSYSTEM=1 GIT_EDITOR=false
git config --global user.name test; git config --global user.email test@example.invalid
git config --global init.defaultBranch main
pass=0 fail=0
bad()  { fail=$((fail+1)); echo "FAIL (line ${BASH_LINENO[1]}): $*"; sed 's/^/    /' "$T/out"; }
ok()   { if "$@" >"$T/out" 2>&1; then pass=$((pass+1)); else bad "$@"; fi; }
no()   { if "$@" >"$T/out" 2>&1; then bad "expected error: $*"; else pass=$((pass+1)); fi; }
# says <text> <cmd...>: output contains text; fails <text> <cmd...>: and it exits non-zero
says()  { local t=$1; shift; "$@" >"$T/out" 2>&1; if grep -qF -- "$t" "$T/out"; then pass=$((pass+1)); else bad "no '$t': $*"; fi; }
fails() { local t=$1; shift; if ! "$@" >"$T/out" 2>&1 && grep -qF -- "$t" "$T/out"; then pass=$((pass+1)); else bad "should fail with '$t': $*"; fi; }
same()  { ok test "$(git rev-parse "$1^{commit}")" = "$(git rev-parse "$2^{commit}")"; }
commit() { printf '%s\n' "$2" > "$1"; git add "$1"; git commit -qm "$1: $2"; }
remote_has() { git ls-remote --exit-code origin "$1" >/dev/null; }
repo() { git init -q --bare "$T/o"; git clone -q "$T/o" "$T/w" 2>/dev/null; cd "$T/w" || exit 1
         commit a 1; git push -q -u origin main; }
# An initialised repo whose version file is VERSION, plus a second clone "w2" on develop.
ready() { repo; "$GF" init >/dev/null 2>&1; echo 0.0.0 > VERSION; git add VERSION; git commit -qm version
          echo '{ "versionFiles": ["VERSION"] }' > .gf-autopilot.json
          ok "$GF" init-commit; git push -q -u origin develop
          git clone -q -b develop "$T/o" "$T/w2"; }
edit()  { echo "$1" > VERSION; printf '# Changelog\n\n## [%s]\n\n- x\n' "$1" > CHANGELOG.md; }
local_release() { ok "$GF" prepare "$1"; edit "$1"; ok "$GF" commit "$1"; ok "$GF" finish "$1"; }

s_init() {
  repo
  says 'not initialized' "$GF" check
  echo x >> a; fails '커밋되지 않은 변경' "$GF" init; git checkout -q a
  ok "$GF" init
  ok "$GF" init
  fails '.gf-autopilot.json' "$GF" init-commit
  printf '{\n  "versionFiles": [\n    "nope"\n  ]\n}\n' > .gf-autopilot.json
  fails 'nope' "$GF" init-commit
  echo '{"versionFiles": []}' > .gf-autopilot.json
  says 'NEXT: git push -u origin develop' "$GF" init-commit
  says '커밋할 변경이 없습니다' "$GF" init-commit
  git push -q -u origin develop
  # fresh clone: develop only on the remote, config not synced
  git clone -q "$T/o" "$T/w2"; cd "$T/w2" || exit 1
  fails 'gf-init' "$GF" prepare 1.0.0
  ok "$GF" init
  same develop origin/develop
  ok git flow config status
}

s_init_variants() {
  mkdir "$T/m"; cd "$T/m" || exit 1; git init -q -b master
  fails '커밋이 없는' "$GF" init
  commit a 1; ok "$GF" init
  no git show-ref --verify refs/heads/main
  ok test "$(git config gitflow.branch.develop.parent)" = master
  mkdir "$T/both"; cd "$T/both" || exit 1; git init -q; commit a 1; git branch master
  fails '--main' "$GF" init
  ok "$GF" init --main main
  mkdir "$T/old"; cd "$T/old" || exit 1; git init -q; commit a 1
  git flow init --preset=classic --main main >/dev/null 2>&1; git switch -q main
  fails '--force' "$GF" init
  ok "$GF" init --force
  ok test "$(git config gitflow.branch.release.tagprefix)" = v
  # another git-flow on PATH
  mkdir "$T/bin"; printf '#!/bin/sh\necho "1.12.3 (AVH Edition)"\n' > "$T/bin/git-flow"; chmod +x "$T/bin/git-flow"
  PATH=$T/bin:$PATH fails 'git-flow-next가 필요' "$GF" check
  printf '#!/bin/sh\necho "2.0.9 (git-flow-next)"\n' > "$T/bin/git-flow"
  PATH=$T/bin:$PATH fails '오래됐습니다' "$GF" check
}

s_detect() {
  repo; mkdir -p sub
  printf '{\n  "name": "x",\n  "version": "1.2.3"\n}\n' > package.json
  printf '[package]\nname = "x"\nversion = "1.2.4"\n[dependencies]\nfoo = { version = "9" }\n' > Cargo.toml
  printf '<project>\n<parent>\n<version>9</version>\n</parent>\n<version>1.2.5</version>\n<dependencies>\n<version>8</version>\n</dependencies>\n</project>\n' > pom.xml
  printf 'org.x=1\nversion=1.2.6\n' > gradle.properties
  printf "plugins {\n  id 'a' version '9'\n}\nversion = '1.2.7'\n" > build.gradle
  printf '[tool.x]\nversion = "9"\n[project]\nversion = "1.2.8"\n' > pyproject.toml
  printf 'module example.com/x\n' > go.mod
  printf '[workspace]\nmembers = []\n' > sub/Cargo.toml
  git add -A
  says 'package.json: 1.2.3' "$GF" detect; says 'Cargo.toml: 1.2.4' "$GF" detect
  says 'pom.xml: 1.2.5' "$GF" detect; says 'gradle.properties: 1.2.6' "$GF" detect
  says 'build.gradle: 1.2.7' "$GF" detect; says 'pyproject.toml: 1.2.8' "$GF" detect
  printf '{\n  "version": "1.2.8"\n}\n' > sub/plugin.json; printf '1.2.8\n' > VERSION
  printf 'const Version string = "1.2.8"\n' > v.go; printf '__version__ = "1.2.8"\n' > sub/v.py
  printf '{\n  "version": "1.2.8"\n}\n' > package-lock.json; printf 'version: 1.2.8\n' > CHANGELOG.md
  git add -A
  for f in sub/plugin.json:2 VERSION:1 v.go:1 sub/v.py:1; do says "$f:" "$GF" detect; done
  "$GF" detect > "$T/detect"
  no grep -E '^(package-lock.json|CHANGELOG.md|package.json|Cargo.toml):[0-9]+:' "$T/detect"
  says 'go.mod: Go' "$GF" detect; says 'sub/Cargo.toml: 자체 버전 없음' "$GF" detect
}

s_release() {
  ready
  says 'latest tag: none' "$GF" current
  fails 'SemVer' "$GF" prepare 1.0
  echo x >> a; fails '커밋되지 않은 변경' "$GF" prepare 1.0.0; git checkout -q a
  # teammate's commit must be part of the release although local develop is stale
  (cd "$T/w2" && commit mate 1 && git push -q origin develop)
  says 'STATE: edit' "$GF" prepare v1.0.0
  ok test -e mate
  says 'STATE: edit' "$GF" prepare 1.0.0
  fails 'BAD VERSION' "$GF" commit 1.0.0
  fails '릴리즈 커밋이 없습니다' "$GF" finish 1.0.0
  edit 1.0.0; git tag stray
  ok "$GF" commit 1.0.0
  says 'STATE: review' "$GF" prepare 1.0.0
  echo more >> CHANGELOG.md; ok "$GF" commit 1.0.0
  ok test "$(git rev-list --count develop..HEAD)" = 1
  fails '다른 release' "$GF" prepare 1.1.0
  ok "$GF" finish 1.0.0
  no remote_has refs/tags/v1.0.0
  says 'STATE: push' "$GF" prepare 1.0.0
  ok "$GF" push 1.0.0
  ok remote_has refs/tags/v1.0.0
  no remote_has refs/tags/stray
  same origin/main main; same origin/develop develop
  ok test "$(git show origin/main:VERSION)" = 1.0.0
  says 'STATE: done' "$GF" prepare 1.0.0
  fails '새 커밋이 없습니다' "$GF" prepare 1.1.0
  commit b 1
  fails '보다 높아야' "$GF" prepare 0.9.0
  fails '보다 높아야' "$GF" prepare 1.0.0-rc.1
  says 'STATE: edit' "$GF" prepare 1.10.0
}

s_order() { # 1.9.0 -> 1.10.0-rc.1 -> 1.10.0
  ready; git tag v1.9.0; commit b 1
  says 'STATE: edit' "$GF" prepare 1.10.0-rc.1
  edit 1.10.0-rc.1; ok "$GF" commit 1.10.0-rc.1; ok "$GF" finish 1.10.0-rc.1
  commit c 1
  fails '보다 높아야' "$GF" prepare 1.9.1
  says 'previous: v1.10.0-rc.1' "$GF" prepare 1.10.0
}

s_go() {
  ready; printf 'module example.com/x\n' > go.mod; git add go.mod; git commit -qm go
  fails '/v2' "$GF" prepare 2.0.0
  printf 'module example.com/x/v2\n' > go.mod; git commit -qam v2
  ok "$GF" prepare 2.0.0
}

s_npm() {
  ready; printf '{\n  "name": "x",\n  "version": "1.0.0"\n}\n' > package.json; cp package.json package-lock.json
  git add package.json package-lock.json
  echo '{ "versionFiles": ["package.json", "VERSION"] }' > .gf-autopilot.json; git commit -qam npm
  ok "$GF" prepare 1.1.0; edit 1.1.0
  sed 's/1\.0\.0/1.1.0/' package-lock.json > package.json
  fails 'BAD ./package-lock.json' "$GF" verify 1.1.0
  cp package.json package-lock.json; ok "$GF" verify 1.1.0
}

s_noremote() {
  mkdir "$T/n"; cd "$T/n" || exit 1; git init -q; commit a 1; commit VERSION 0
  ok "$GF" init; echo '{"versionFiles":["VERSION"]}' > .gf-autopilot.json; ok "$GF" init-commit
  local_release 1.0.0
  says '생략' "$GF" push 1.0.0
  says 'STATE: done' "$GF" prepare 1.0.0
}

s_conflict_main() { # main has a change develop never got
  ready; git switch -q main; commit a prod; git push -q origin main; git switch -q develop; commit a dev
  ok "$GF" prepare 1.0.0; edit 1.0.0; ok "$GF" commit 1.0.0
  fails 'CONFLICT: main' "$GF" finish 1.0.0
  says 'STATE: conflict' "$GF" prepare 1.0.0
  fails '해결되지 않은 충돌' "$GF" finish 1.0.0
  ok git flow release finish --abort 1.0.0
  says 'STATE: review' "$GF" prepare 1.0.0
  fails 'CONFLICT: main' "$GF" finish 1.0.0
  echo both > a; git add a
  ok "$GF" finish 1.0.0
  ok test "$(git tag -l --format='%(contents:subject)' v1.0.0)" = 'Release 1.0.0'
  ok "$GF" push 1.0.0
  ok test "$(git show origin/develop:a)" = both
}

s_conflict_develop() { # develop moves on while the release is open
  ready; ok "$GF" prepare 1.0.0; edit 1.0.0; ok "$GF" commit 1.0.0
  (cd "$T/w2" && commit VERSION other && git push -q origin develop)
  fails 'CONFLICT: develop' "$GF" finish 1.0.0
  echo 1.0.0 > VERSION; git add VERSION
  ok "$GF" finish 1.0.0
  ok "$GF" push 1.0.0
}

s_race() { # remote changes between finish and push
  ready; local_release 1.0.0
  (cd "$T/w2" && commit late 1 && git push -q origin develop)
  says '병합했습니다' "$GF" push 1.0.0
  ok remote_has refs/tags/v1.0.0
  ok git cat-file -e origin/develop:late
  no git cat-file -e origin/main:late
}

s_rejected() { # protected main: nothing may reach the remote
  ready; before=$(git ls-remote origin)
  printf '#!/bin/sh\n[ "$1" != refs/heads/main ]\n' > "$T/o/hooks/update"; chmod +x "$T/o/hooks/update"
  local_release 1.0.0
  fails '원격은 바뀌지 않았고' "$GF" push 1.0.0
  ok test "$before" = "$(git ls-remote origin)"
  rm "$T/o/hooks/update"
  says 'STATE: push' "$GF" prepare 1.0.0
  ok "$GF" push 1.0.0
}

s_diverged() {
  ready; (cd "$T/w2" && commit m 1 && git push -q origin develop); commit m 2
  fails '갈라졌습니다' "$GF" prepare 1.0.0
  ok test "$(git branch --list 'release/*')" = ''
}

all="init init_variants detect release order go npm noremote conflict_main conflict_develop race rejected diverged"
list=${*:-$all}
for s in $list; do
  ( T=$ROOT/$s; mkdir "$T"; "s_$s"; echo "$s: passed $pass, failed $fail"; [ $fail = 0 ] && touch "$T/ok" ) >"$ROOT/$s.log" 2>&1 &
done
wait
rc=0
for s in $list; do cat "$ROOT/$s.log"; [ -e "$ROOT/$s/ok" ] || rc=1; done
exit $rc
