# gf-autopilot

반복해서 쓰는 단순한 git-flow 패턴을 고정한 Claude Code 플러그인입니다.

| 명령 | 하는 일 |
|---|---|
| `/gf-autopilot:gf-init` | 디펜던시 확인, git-flow 초기화, 버전 파일 제안과 등록 |
| `/gf-autopilot:gf-release 1.4.0` | 버전 변경, CHANGELOG 작성, 병합, 태그, push |

`gf-init`은 명령을 직접 입력할 때만 실행됩니다. `gf-release`는 "1.4.0 릴리즈해 줘"처럼 말로 요청해도 실행되며, 병합하기 전에 내용을 보여주고 한 번 확인받으며, 중간에 멈추면 같은 명령으로 이어서 진행합니다.

## 준비

[git-flow-next](https://git-flow.sh/) 2.1.0 이상이 필요합니다. git-flow-avh와는 함께 쓸 수 없습니다.

```bash
brew install git-flow-next
```

## 설치

```bash
claude plugin marketplace add /path/to/gf-autopilot
```

```bash
claude plugin install gf-autopilot@gf-autopilot
```

설치하지 않고 한 세션에서만 써보려면:

```bash
claude --plugin-dir /path/to/gf-autopilot
```

## 레포에 생기는 파일

- `.gitflow`: git-flow 설정. 새로 clone한 뒤 `gf-init`을 실행하면 이 설정이 적용됩니다.
- `.gf-autopilot.json`: 릴리즈할 때 버전을 바꿀 파일 목록.

```json
{
  "versionFiles": ["package.json", "src/version.ts"]
}
```

## 지원하지 않는 것

- 패키지마다 버전이 다른 모노레포
- main이 보호되어 PR로만 병합하는 레포
- npm publish, GitHub Release, 배포

## 개발

- `skills/`: 진행 순서, 버전 파일 수정, CHANGELOG 작성, 충돌 해결처럼 Claude가 판단할 일을 적은 지침
- `scripts/gf.sh`: 사전 확인, 초기화, 브랜치 시작, 병합, 태그, push처럼 매번 똑같아야 하는 git 작업. 스킬이 호출합니다.
- `tests/run.sh`: 임시 저장소에서 실제 git-flow-next로 `gf.sh`를 검사

```bash
tests/run.sh
```
