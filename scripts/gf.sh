#!/usr/bin/env bash
# Fixed git-flow steps behind the gf-init and gf-release skills. Needs git-flow-next.
# Must run on bash 3.2 (macOS).
set -uo pipefail

MIN_VERSION=2.1.0
CONFIG=.gf-autopilot.json
DEVELOP=develop
ORIGIN=origin
export GIT_MERGE_AUTOEDIT=no

die()  { echo "ERROR: $*" >&2; exit 1; }
info() { echo "gf: $*"; }

usage() {
  cat <<'U'
usage: gf.sh <command>
  gf-init:    check | init [--main B] [--force] | detect | init-commit
  gf-release: current | prepare V | verify V | commit V | finish V | push V
U
}

# --- helpers ---------------------------------------------------------------

local_exists()  { git show-ref --verify --quiet "refs/heads/$1"; }
remote_exists() { git show-ref --verify --quiet "refs/remotes/$ORIGIN/$1"; }
tag_exists()    { git show-ref --verify --quiet "refs/tags/$1"; }
has_origin()    { git remote get-url "$ORIGIN" >/dev/null 2>&1; }
current()       { git symbolic-ref -q --short HEAD; }
is_ancestor()   { git merge-base --is-ancestor "$1" "$2"; }
merging()       { git rev-parse -q --verify MERGE_HEAD >/dev/null; }
finishing()     { [ -f "$(git rev-parse --git-path gitflow/state/merge.json)" ]; }
is_clean()      { git diff --quiet && git diff --cached --quiet; }
fetch()         { if has_origin; then git fetch -q "$ORIGIN" || die "$ORIGIN fetch에 실패했습니다."; fi; }
switch_to()     { [ "$(current)" = "$1" ] || git switch -q "$1" || die "$1 로 전환하지 못했습니다."; }

in_repo() {
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "git 저장소가 아닙니다."
  cd "$(git rev-parse --show-toplevel)" || exit 1
}

require_clean() {
  if merging || finishing; then die "병합이 진행 중입니다. 먼저 끝내거나 취소하세요."; fi
  is_clean || die "커밋되지 않은 변경이 있습니다. 커밋하거나 stash한 뒤 다시 실행하세요."
}

# Create the local branch if only the remote has it, else fast-forward it.
sync() {
  local b=$1
  if ! local_exists "$b"; then
    remote_exists "$b" || die "브랜치가 없습니다: $b"
    git branch -q --track "$b" "$ORIGIN/$b" || exit 1
    return 0
  fi
  remote_exists "$b" || return 0
  is_ancestor "$ORIGIN/$b" "$b" && return 0
  is_ancestor "$b" "$ORIGIN/$b" || die "$b 와 $ORIGIN/$b 가 갈라졌습니다. 먼저 정리해야 합니다."
  if [ "$(current)" = "$b" ]; then git merge -q --ff-only "$ORIGIN/$b" || exit 1
  else git fetch -q . "refs/remotes/$ORIGIN/$b:refs/heads/$b" || exit 1; fi
  info "$b 를 $ORIGIN/$b 로 fast-forward 했습니다."
}

# True if SemVer $1 is lower than $2.
semver_lt() {
  local a=${1%%-*} b=${2%%-*} pa='' pb=''
  [ "$1" = "$2" ] && return 1
  if [ "$a" != "$b" ]; then
    [ "$(printf '%s\n%s\n' "$a" "$b" | sort -t. -k1,1n -k2,2n -k3,3n | head -1)" = "$a" ]
    return
  fi
  case $1 in *-*) pa=${1#*-} ;; esac
  case $2 in *-*) pb=${2#*-} ;; esac
  [ -z "$pa" ] && return 1
  [ -z "$pb" ] && return 0
  [ "$(printf '%s\n%s\n' "$pa" "$pb" | sort -V | head -1)" = "$pa" ]
}

latest_tag() {
  git -c versionsort.suffix=- tag --list 'v*' --sort=-version:refname |
    grep -E '^v[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' | head -1
}

# Print the project's own version from a known manifest; nothing for other files.
file_version() {
  case ${1##*/} in
    package.json|package-lock.json)
      sed -n 's/^[[:space:]]*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$1" | head -1 ;;
    Cargo.toml|pyproject.toml)
      awk '/^[[:space:]]*\[/ { on = ($0 ~ /^[[:space:]]*\[(package|workspace\.package|project|tool\.poetry)\]/) }
           on && /^[[:space:]]*version[[:space:]]*=[[:space:]]*"/ { split($0, p, "\""); print p[2]; exit }' "$1" ;;
    pom.xml)
      awk '/<parent>/ { skip = 1 } /<\/parent>/ { skip = 0; next }
           /<(dependencies|dependencyManagement|build|properties|profiles)>/ { exit }
           !skip && /<version>/ { sub(/.*<version>[[:space:]]*/, ""); sub(/[[:space:]]*<\/version>.*/, ""); print; exit }' "$1" ;;
    gradle.properties)
      sed -n 's/^[[:space:]]*version[[:space:]]*[=:][[:space:]]*\([^[:space:]]*\).*/\1/p' "$1" | head -1 ;;
    build.gradle|build.gradle.kts)
      sed -n "s/^version[[:space:]]*=\{0,1\}[[:space:]]*[\"']\([^\"']*\)[\"'].*/\1/p" "$1" | head -1 ;;
  esac
}

is_manifest() {
  case ${1##*/} in
    package.json|Cargo.toml|pyproject.toml|pom.xml|gradle.properties|build.gradle|build.gradle.kts) ;;
    *) return 1 ;;
  esac
}

version_files() {
  [ -f "$CONFIG" ] || die "$CONFIG 이 없습니다. gf-init을 먼저 실행하세요."
  tr '\n' ' ' < "$CONFIG" | grep -Eq '"versionFiles"[[:space:]]*:[[:space:]]*\[' ||
    die "$CONFIG 에 versionFiles 배열이 없습니다."
  tr '\n' ' ' < "$CONFIG" | sed 's/.*"versionFiles"[[:space:]]*:[[:space:]]*\[\([^]]*\)\].*/\1/' |
    grep -o '"[^"]*"' | tr -d '"'
  return 0
}

require_version_files() {
  local files f
  files=$(version_files) || exit 1
  while IFS= read -r f; do
    [ -z "$f" ] || [ -f "$f" ] || die "$CONFIG 에 등록된 파일이 없습니다: $f"
  done <<< "$files"
}

require_deps() {
  local v
  command -v git >/dev/null || die "git이 없습니다. (macOS: brew install git)"
  v=$(git flow version 2>/dev/null) || die "git-flow-next가 없습니다. (macOS: brew install git-flow-next)"
  case $v in
    *git-flow-next*) ;;
    *) die "다른 git-flow가 설치되어 있습니다: $v
git-flow-next가 필요합니다. (macOS: brew uninstall git-flow-avh && brew install git-flow-next)" ;;
  esac
  v=$(echo "$v" | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -1)
  if semver_lt "$v" "$MIN_VERSION"; then die "git-flow-next $v 는 오래됐습니다. $MIN_VERSION 이상이 필요합니다."; fi
  echo "git-flow-next $v"
}

initialized() { [ "$(git config --bool gitflow.initialized 2>/dev/null)" = true ]; }

load_release() { # version
  require_deps >/dev/null; in_repo
  initialized || die "git-flow가 초기화되지 않았습니다. gf-init을 먼저 실행하세요."
  [ "$(git config gitflow.branch.release.tagprefix)" = v ] || die "태그 접두사가 v가 아닙니다. gf-init을 다시 실행하세요."
  MAIN=$(git config "gitflow.branch.$DEVELOP.parent") || die "develop의 상위 브랜치 설정이 없습니다."
  [ $# -gt 0 ] || return 0
  V=${1#v}
  [[ $V =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z]+([.-][0-9A-Za-z]+)*)?$ ]] ||
    die "SemVer 버전이 필요합니다. (예: 1.4.0) 입력: '$V'"
  TAG=v$V; BRANCH=release/$V; MESSAGE="chore(release): $TAG"
}

released_remotely() { has_origin && [ -n "$(git ls-remote --tags "$ORIGIN" "refs/tags/$TAG")" ]; }
release_commit()    { git log --format=%s "$DEVELOP..$BRANCH" | grep -Fxq "$MESSAGE"; }

# --- gf-init ---------------------------------------------------------------

cmd_check() {
  require_deps
  in_repo
  git rev-parse -q --verify HEAD >/dev/null || die "커밋이 없는 저장소입니다. 첫 커밋을 만든 뒤 실행하세요."
  echo "git-flow: $(initialized && echo initialized || echo 'not initialized'), .gitflow: $([ -f .gitflow ] && echo yes || echo no), $CONFIG: $([ -f "$CONFIG" ] && echo yes || echo no)"
  echo "remote: $(has_origin && echo "$ORIGIN" || echo none)"
}

cmd_init() {
  local main='' force=0 b opts
  while [ $# -gt 0 ]; do
    case $1 in
      --main) [ $# -ge 2 ] || die "--main 의 값이 필요합니다."; main=$2; shift 2 ;;
      --force) force=1; shift ;;
      *) die "알 수 없는 옵션: $1" ;;
    esac
  done
  cmd_check >/dev/null || exit 1
  in_repo; require_clean; fetch

  # An existing develop comes first: git-flow would otherwise create an
  # unrelated one from main, and .gitflow may exist only on develop.
  if local_exists "$DEVELOP" || remote_exists "$DEVELOP"; then sync "$DEVELOP"; switch_to "$DEVELOP"; fi

  if [ -f .gitflow ]; then
    if git flow config status >/dev/null 2>&1; then info "이미 초기화되어 있습니다."
    else git flow config sync || exit 1; fi
  else
    if initialized && [ $force = 0 ]; then
      git config --get-regexp '^gitflow\.branch\..*\.(parent|prefix|tagprefix)$'
      die "공유 설정(.gitflow) 없이 이미 초기화되어 있습니다. 위 설정을 표준 설정으로 덮어쓰려면 --force가 필요합니다."
    fi
    if [ -z "$main" ]; then
      for b in main master; do
        if local_exists "$b" || remote_exists "$b"; then
          [ -z "$main" ] || die "main과 master가 모두 있습니다. --main으로 지정하세요."
          main=$b
        fi
      done
      [ -n "$main" ] || die "운영 브랜치를 찾지 못했습니다. --main으로 지정하세요."
    fi
    [ "$main" != "$DEVELOP" ] || die "운영 브랜치는 develop일 수 없습니다."
    sync "$main"
    # Always pass --main: the preset alone creates a new main next to master.
    opts=(--shared --preset=classic --main "$main" -t v)
    [ $force = 1 ] && opts+=(--force)
    git flow init "${opts[@]}" </dev/null || die "git flow init에 실패했습니다."
    switch_to "$DEVELOP"
  fi
  [ "$(git config gitflow.branch.release.tagprefix)" = v ] ||
    die "이 레포의 태그 접두사가 v가 아닙니다('$(git config gitflow.branch.release.tagprefix)'). gf-autopilot은 v만 지원합니다."
  info "운영 브랜치: $(git config "gitflow.branch.$DEVELOP.parent"), 개발 브랜치: $DEVELOP, 태그 접두사: v"
}

# Known manifests first, then any other tracked line that looks like a version.
# The second part is a hint list: it also catches dependency and tool versions.
cmd_detect() {
  local f v found
  in_repo
  echo "manifests:"
  git ls-files | while IFS= read -r f; do
    if [ "${f##*/}" = go.mod ]; then echo "$f: Go 모듈 (버전은 git 태그)"; continue; fi
    is_manifest "$f" && [ -f "$f" ] || continue
    v=$(file_version "$f")
    if [ -n "$v" ]; then echo "$f: $v"; else echo "$f: 자체 버전 없음"; fi
  done
  found=$(
    git grep -nIiE "version[\"'_]*( string)?[[:space:]]*[:=>][[:space:]]*[\"']?v?[0-9]+\.[0-9]+\.[0-9]+" -- \
      . ':!*.lock' ':!*lock.json' ':!*lock.yaml' ':!go.sum' ':(exclude,icase)*changelog*' ':!vendor/' ':!node_modules/'
    git grep -nIiE '^v?[0-9]+\.[0-9]+\.[0-9]+[^[:space:]]*$' -- ':(icase)version' ':(icase)*/version' ':(icase)*version.txt'
  )
  found=$(printf '%s\n' "$found" | while IFS= read -r f; do
    if [ -n "$f" ] && ! is_manifest "${f%%:*}"; then printf '%.160s\n' "$f"; fi
  done | sort -u)
  echo "other candidates:"
  printf '%s\n' "$found" | head -40
  [ "$(printf '%s\n' "$found" | wc -l)" -le 40 ] || echo "... 40줄까지만 표시"
}

cmd_init_commit() {
  in_repo
  [ "$(current)" = "$DEVELOP" ] || die "develop 브랜치에서 실행해야 합니다."
  [ -f .gitflow ] || die ".gitflow가 없습니다. init을 먼저 실행하세요."
  require_version_files
  git add -- .gitflow "$CONFIG" || exit 1
  if git diff --cached --quiet -- .gitflow "$CONFIG"; then info "커밋할 변경이 없습니다."
  else git commit -q -m "chore: configure gf-autopilot" -- .gitflow "$CONFIG" || die "커밋에 실패했습니다."
       info "커밋했습니다: $(git log -1 --oneline)"; fi
  if has_origin && { ! remote_exists "$DEVELOP" || ! is_ancestor "$DEVELOP" "$ORIGIN/$DEVELOP"; }; then
    echo "NEXT: git push -u $ORIGIN $DEVELOP"
  fi
}

# --- gf-release ------------------------------------------------------------

cmd_current() {
  local f files t
  load_release; t=$(latest_tag)
  echo "latest tag: ${t:-none}"
  files=$(version_files) || exit 1
  while IFS= read -r f; do
    if [ -n "$f" ] && is_manifest "$f"; then echo "$f: $(file_version "$f")"; fi
  done <<< "$files"
}

# Work out where the release of V stands, start it if it is new, print STATE.
cmd_prepare() {
  local last other range module major
  load_release "${1:-}"; fetch

  if finishing; then
    echo "STATE: conflict"; git diff --name-only --diff-filter=U | sed 's/^/  /'; return 0
  fi
  if released_remotely; then echo "STATE: done"; return 0; fi
  other=$(git for-each-ref --format='%(refname:short)' refs/heads/release "refs/remotes/$ORIGIN/release" |
          grep -vx -e "$BRANCH" | head -1)
  [ -z "$other" ] || die "다른 release 브랜치가 있습니다: $other"

  if local_exists "$BRANCH"; then
    if tag_exists "$TAG"; then die "finish가 비정상 중단됐습니다. $BRANCH 와 $TAG 가 함께 있습니다."; fi
    if [ "$(current)" != "$BRANCH" ]; then require_clean; switch_to "$BRANCH"; fi
    if release_commit; then echo "STATE: review"; else echo "STATE: edit"; fi
  elif tag_exists "$TAG"; then
    if has_origin; then echo "STATE: push"; else echo "STATE: done"; fi
    return 0
  else
    require_clean
    # `release start` fetches but still branches from a stale local develop.
    sync "$MAIN"; sync "$DEVELOP"; switch_to "$DEVELOP"
    if [ -f .gitflow ]; then
      git flow config status >/dev/null 2>&1 || die "git-flow 설정이 .gitflow와 다릅니다. gf-init을 다시 실행하세요."
    fi
    require_version_files
    last=$(latest_tag)
    if [ -n "$last" ]; then
      semver_lt "${last#v}" "$V" || die "$V 는 마지막 버전 ${last#v} 보다 높아야 합니다."
      [ "$(git rev-list --count --no-merges "$last..$DEVELOP")" -gt 0 ] || die "$last 이후 새 커밋이 없습니다."
    fi
    major=${V%%.*}
    if [ -f go.mod ] && [ "$major" -ge 2 ]; then
      module=$(awk '$1 == "module" { print $2; exit }' go.mod)
      case $module in
        */v"$major") ;;
        *) die "Go 모듈은 v$major 부터 경로가 /v$major 로 끝나야 합니다(현재: $module). develop에서 먼저 바꾸세요." ;;
      esac
    fi
    git flow release start "$V" --no-fetch --no-worktree >/dev/null || die "release 브랜치를 시작하지 못했습니다."
    [ "$(current)" = "$BRANCH" ] || die "$BRANCH 로 전환되지 않았습니다."
    echo "STATE: edit"
  fi
  last=$(latest_tag)
  range=${last:+$last..}$DEVELOP
  echo "branch: $BRANCH"
  echo "previous: ${last:-none}"
  echo "log: git log $range --no-merges"
  echo "version files:"; version_files | sed 's/^/  /'
}

cmd_verify() {
  local files f got lock bad=0
  load_release "${1:-}"
  files=$(version_files) || exit 1
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if [ ! -f "$f" ]; then echo "MISSING $f"; bad=1; continue; fi
    if is_manifest "$f"; then got=$(file_version "$f")
    elif grep -Fq -- "$V" "$f"; then got=$V; else got='새 버전 없음'; fi
    if [ "$got" = "$V" ]; then echo "ok $f"; else echo "BAD $f: ${got:-버전 없음}"; bad=1; fi
    lock=$(dirname "$f")/package-lock.json
    if [ "${f##*/}" = package.json ] && [ -f "$lock" ] && [ "$(file_version "$lock")" != "$V" ]; then
      echo "BAD $lock: $(file_version "$lock")"; bad=1
    fi
  done <<< "$files"
  if [ -f CHANGELOG.md ] && grep -E '^#+ ' CHANGELOG.md | grep -Fq -- "$V"; then echo "ok CHANGELOG.md"
  else echo "BAD CHANGELOG.md: $V 제목 없음"; bad=1; fi
  [ $bad = 0 ] || die "릴리즈 내용이 완성되지 않았습니다."
}

cmd_commit() {
  load_release "${1:-}"
  [ "$(current)" = "$BRANCH" ] || die "$BRANCH 에서 실행해야 합니다."
  cmd_verify "$V" || exit 1
  # The tree was clean when the branch started, so every tracked change is ours.
  git add -u && git add -- CHANGELOG.md || exit 1
  if git diff --cached --quiet; then info "커밋할 변경이 없습니다."
  elif [ "$(git log -1 --format=%s)" = "$MESSAGE" ]; then git commit -q --amend --no-edit || die "커밋에 실패했습니다."
  else git commit -q -m "$MESSAGE" || die "커밋에 실패했습니다."; fi
  git show --stat --format='%h %s' HEAD
  git ls-files --others --exclude-standard | sed 's/^/untracked (커밋 안 됨): /'
}

cmd_finish() {
  local rc
  load_release "${1:-}"
  if finishing; then
    [ -z "$(git diff --name-only --diff-filter=U)" ] || die "해결되지 않은 충돌이 있습니다. 해결하고 git add 하세요."
    # The message is repeated because git-flow does not remember it.
    GIT_EDITOR=true git flow release finish --continue "$V" --no-push -m "Release $V"; rc=$?
  else
    local_exists "$BRANCH" || die "$BRANCH 가 없습니다."
    require_clean; switch_to "$BRANCH"
    release_commit || die "릴리즈 커밋이 없습니다."
    cmd_verify "$V" >/dev/null || exit 1
    fetch; sync "$MAIN"; sync "$DEVELOP"
    git flow release finish "$V" --no-push --no-fetch -m "Release $V"; rc=$?
  fi
  if finishing; then
    echo "CONFLICT: $(current) 에 병합하던 중 충돌" >&2
    git diff --name-only --diff-filter=U | sed 's/^/  /' >&2
    echo "해결하고 git add만 한 뒤(커밋 금지) finish를 다시 실행하세요." >&2
    exit 3
  fi
  [ $rc = 0 ] || die "finish에 실패했습니다."
  # Do not rely on the exit code alone.
  tag_exists "$TAG" || die "태그 $TAG 가 없습니다."
  if local_exists "$BRANCH"; then die "$BRANCH 가 남아 있습니다."; fi
  is_ancestor "$TAG" "$MAIN" && is_ancestor "$MAIN" "$DEVELOP" || die "$TAG 가 $MAIN 과 $DEVELOP 에 병합되지 않았습니다."
  info "로컬 릴리즈 완료: $TAG. 아직 push하지 않았습니다."
}

cmd_push() {
  load_release "${1:-}"
  if ! has_origin; then info "원격이 없어 push를 생략합니다."; return 0; fi
  require_clean
  tag_exists "$TAG" || die "태그 $TAG 가 없습니다. finish를 먼저 실행하세요."
  if local_exists "$BRANCH"; then die "$BRANCH 가 아직 마무리되지 않았습니다."; fi
  fetch
  if released_remotely; then info "$TAG 는 이미 push되어 있습니다."; return 0; fi
  if remote_exists "$MAIN" && ! is_ancestor "$ORIGIN/$MAIN" "$MAIN"; then
    die "$ORIGIN/$MAIN 에 로컬에 없는 커밋이 있습니다. 자동으로 처리하지 않습니다."
  fi
  if remote_exists "$DEVELOP" && ! is_ancestor "$ORIGIN/$DEVELOP" "$DEVELOP"; then
    switch_to "$DEVELOP"
    if ! git merge -q --no-edit "$ORIGIN/$DEVELOP"; then
      echo "CONFLICT: $ORIGIN/$DEVELOP 을 $DEVELOP 에 병합하던 중 충돌" >&2
      echo "해결하고 git add, git commit --no-edit 한 뒤 push를 다시 실행하세요." >&2
      exit 3
    fi
    info "그사이 추가된 $ORIGIN/$DEVELOP 커밋을 $DEVELOP 에 병합했습니다."
  fi
  is_ancestor "$TAG" "$MAIN" && is_ancestor "$MAIN" "$DEVELOP" || die "$TAG 가 $MAIN 과 $DEVELOP 에 병합되지 않았습니다."
  # Not `finish --push`: that pushes refs one by one and can leave only main updated.
  git push --atomic "$ORIGIN" "refs/heads/$MAIN" "refs/heads/$DEVELOP" "refs/tags/$TAG" ||
    die "push가 거부됐습니다. 원격은 바뀌지 않았고 로컬 릴리즈는 그대로 있습니다."
  info "push 완료: $MAIN, $DEVELOP, $TAG"
}

c=${1:-}; [ $# -gt 0 ] && shift
case $c in
  check|init|detect|current|prepare|verify|commit|finish|push) "cmd_$c" "$@" ;;
  init-commit) cmd_init_commit ;;
  ''|-h|--help|help) usage ;;
  *) usage >&2; exit 2 ;;
esac
