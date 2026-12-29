---
name: gf-release
description: 새 버전을 받아 git-flow 릴리즈를 수행한다. 메타 파일 버전 변경, CHANGELOG.md 작성, 병합, 태그, push까지 진행한다. 사용자가 현재 레포를 지금 릴리즈하라고 분명히 요청하거나("1.4.0 릴리즈해 줘") 중단된 릴리즈를 이어가라고 할 때만 사용한다. 릴리즈에 관한 질문, 계획, 버전 논의에는 사용하지 않는다.
argument-hint: "<버전, 예: 1.4.0>"
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" current) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" prepare *) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" verify *) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" commit *)
---

릴리즈할 버전: $ARGUMENTS

아래 순서를 그대로 따른다. 브랜치 시작, 병합, 태그, push는 `gf.sh`로만 한다.
`gf.sh`가 `ERROR`로 멈추면 우회하지 말고 메시지와 해결 방법을 사용자에게 알린다.
아래 예시의 `1.4.0`은 실제 버전으로 바꾼다.

버전이 비어 있고 대화에서도 사용자가 버전을 정하지 않았으면, 현재 버전을 보여주고 새 버전을 묻는다.
버전을 임의로 정하지 않는다.

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" current
```

## 1. 준비

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" prepare 1.4.0
```

출력의 `STATE`에 따라 이동한다. 중단된 릴리즈도 같은 방법으로 이어간다.

| STATE | 의미 | 다음 |
|---|---|---|
| `edit` | release 브랜치가 준비됨 | 2번 |
| `review` | 릴리즈 커밋이 있음 | 4번 |
| `conflict` | 병합 충돌로 멈춤 | "충돌 해결" |
| `push` | 로컬 릴리즈가 끝남 | push할지 확인받고 6번 |
| `done` | 이미 릴리즈됨 | 알리고 종료 |

## 2. 버전 파일 수정

`version files`에 나온 파일을 모두 새 버전으로 바꾼다. 다른 파일의 버전은 바꾸지 않는다.

| 파일 | 방법 |
|---|---|
| `package.json` | 같은 폴더에 `package-lock.json`이 있으면 그 폴더에서 `npm version 1.4.0 --no-git-tag-version --allow-same-version --ignore-scripts`. 없으면 `version`만 수정 |
| `Cargo.toml` | `[package]` 또는 `[workspace.package]`의 `version` 수정. `Cargo.lock`이 커밋되어 있으면 `cargo update --workspace` |
| `pom.xml` | 프로젝트 자신의 `<version>` 수정. `<parent>`와 의존성은 건드리지 않는다. 하위 모듈이 있으면 `mvn versions:set -DnewVersion=1.4.0 -DgenerateBackupPoms=false` |
| `gradle.properties`, `build.gradle(.kts)` | `version` 값 수정 |
| `pyproject.toml` | `[project]` 또는 `[tool.poetry]`의 `version` 수정 |
| 그 외 | 이전 버전 문자열을 새 버전으로 교체. 이전 버전이 여러 곳에 있고 모두 이 프로젝트의 버전인지 분명하지 않으면 묻는다 |

목록이 비어 있으면(Go 등) 건너뛴다.

## 3. CHANGELOG.md 작성

1. `prepare`가 출력한 `log` 명령으로 커밋을 읽는다. 메시지만으로 알 수 없는 변경은 diff를 본다.
2. CHANGELOG.md가 있으면 그 형식과 언어를 따른다. 없으면 한국어로 아래 형식의 파일을 만든다.

   ```markdown
   # Changelog

   ## [1.4.0] - YYYY-MM-DD

   ### Added

   - 로그인 화면을 추가했습니다.
   ```

3. 새 버전을 맨 위(`[Unreleased]`가 있으면 그 바로 아래)에 넣는다. 날짜는 `date +%F`로 얻는다.
4. `Added`, `Changed`, `Fixed`, `Removed` 중 해당하는 것만 쓴다. 호환되지 않는 변경은 `**BREAKING**`으로
   시작한다.
5. 커밋 메시지를 옮겨 적지 말고 사용자에게 보이는 변화로 쓴다. 관련된 커밋은 한 줄로 합친다.
   리팩터링, 테스트, CI, 문서 작업은 뺀다. 남는 것이 없으면 `Changed`에 "내부 개선"이라고 쓴다.
6. 커밋에서 확인되지 않는 내용은 쓰지 않는다.
7. `[Unreleased]`의 항목은 새 버전으로 옮기고 제목만 남긴다. 파일 하단에 버전 비교 링크가 있으면
   새 버전도 추가한다.

## 4. 커밋과 확인

`STATE: review`로 왔으면 커밋은 건너뛴다.

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" commit 1.4.0
```

버전이 덜 바뀌었거나 CHANGELOG가 빠졌으면 `BAD`로 알려준다. 고치고 다시 실행한다.
`untracked`로 나온 파일이 릴리즈에 필요해 보이면 알린다.

그런 다음 사용자에게 아래를 보여주고 **진행할지 한 번 확인받는다**. 확인 전에는 5번으로 가지 않는다.

- 버전 변화(이전 → 새 버전)와 바뀐 파일
- 이번 버전의 CHANGELOG 내용 전체
- 승인하면 main과 develop에 병합하고, 태그 `v1.4.0`과 함께 원격에 push한다는 것

수정 요청이 있으면 고치고 `commit`을 다시 실행한 뒤(같은 커밋에 합쳐진다) 다시 보여준다.

## 5. 병합과 태그

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" finish 1.4.0
```

`CONFLICT`가 나오면 "충돌 해결"로 간다.

## 6. push

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" push 1.4.0
```

main, develop, 태그를 한 번에 올리며 하나라도 거부되면 원격은 바뀌지 않는다. 보호된 브랜치라서
거부되면 우회하지 않고 알린다.

push 중 `CONFLICT`가 나오면 이때만 해결한 뒤 `git add`, `git commit --no-edit`까지 하고 `push`를 다시
실행한다.

## 7. 결과 보고

버전, 태그, push 여부를 짧게 알린다.

## 충돌 해결

`finish` 중에 난 충돌에 적용한다.

1. 충돌 파일을 읽고 양쪽 의도를 살려 해결한다. 버전 파일은 새 버전으로 한다. 어느 쪽이 맞는지
   코드로 판단할 수 없으면 묻는다.
2. 해결한 파일을 `git add`한다. **`git commit`은 하지 않는다.** 커밋하면 git-flow가 이어서 진행하지 못한다.
3. 무엇을 어떻게 해결했는지 알리고 `finish`를 다시 실행한다. develop에서 한 번 더 충돌할 수 있다.

사용자가 그만두길 원하면 취소한다. main과 태그가 원래대로 돌아가고 release 브랜치는 남는다.

```bash
git flow release finish --abort 1.4.0
```
