---
name: gf-init
description: 레포지토리에서 gf-autopilot을 쓸 수 있게 디펜던시를 확인하고 git-flow를 표준 설정으로 초기화한다.
disable-model-invocation: true
allowed-tools: Bash("${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" check) Bash("${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" detect)
---

레포를 gf-autopilot용으로 초기화한다. 여러 번 실행해도 안전하다. 아래 순서를 그대로 따른다.
`gf.sh`가 `ERROR`로 멈추면 우회하지 말고 메시지와 해결 방법을 사용자에게 알린다.

## 1. 디펜던시 확인

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" check
```

도구가 없거나 맞지 않으면 오류에 나온 설치 명령을 보여주고, 동의를 받은 뒤 실행한다.

## 2. git-flow 초기화

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" init
```

- main과 master가 모두 있다고 하면 어느 쪽이 운영 브랜치인지 묻고 `--main <이름>`을 붙인다.
- `--force`가 필요하다고 하면 출력된 기존 설정을 보여주고, 덮어써도 되는지 확인받은 뒤에만 붙인다.

## 3. 버전 파일 결정

`.gf-autopilot.json`이 이미 있으면 내용을 보여주고 4번으로 간다.

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" detect
```

1. `manifests`에서 이 레포 자신의 버전이 적힌 파일을 고른다. 예제, 테스트 픽스처, `자체 버전 없음`으로
   나온 파일은 뺀다.
2. 자동 감지 목록 밖에서 함께 바꿔야 할 파일을 찾는다.
   - `other candidates`의 각 줄을 해당 파일에서 확인한다. 이 레포 자신의 버전만 남기고 의존성, 도구,
     스키마, API 버전은 뺀다. 자주 해당하는 예: `.claude-plugin/plugin.json`, 브라우저 확장의
     `manifest.json`, `Chart.yaml`, `pubspec.yaml`, `*.csproj`, `VERSION`, 소스의 버전 상수.
   - 버전을 알면 `git grep -nF '<버전>'`으로 다른 위치도 찾는다. README의 설치 명령이나 배지, 배포
     설정의 이미지 태그 등이 해당한다.
   - lock 파일과 CHANGELOG.md는 넣지 않는다.
3. 파일끼리 버전이 다르면 알린다. 패키지마다 따로 버전을 올리는 모노레포는 지원하지 않으므로 멈춘다.
4. 필요한 도구를 확인한다. `package-lock.json`이 있으면 `npm`, `Cargo.lock`이 있으면 `cargo`,
   하위 모듈이 있는 `pom.xml`이면 `mvn`이 필요하다. 없으면 알린다.
5. 아래처럼 나눠 제안하고 확인받는다. 추가 후보가 없으면 없다고 알리고, 후보로 나왔지만 뺀 파일이
   있으면 이유를 한 줄로 알린다. 등록할 파일이 하나도 없어도(Go 등) 목록을 비운 채 진행할지 확인한다.

   | 구분 | 파일 | 현재 버전 | 이유 |
   |---|---|---|---|
   | 자동 감지 | `package.json` | 1.3.0 | npm 패키지 버전 |
   | 추가 제안 | `src/version.ts` | 1.3.0 | 화면에 표시되는 버전 상수 |

6. 확인받은 목록으로 레포 루트에 `.gf-autopilot.json`을 만든다.

   ```json
   {
     "versionFiles": ["package.json", "src/version.ts"]
   }
   ```

## 4. 커밋과 push

```bash
"${CLAUDE_PLUGIN_ROOT}/scripts/gf.sh" init-commit
```

출력에 `NEXT: git push`가 있으면 develop을 push할지 묻고, 동의하면 그 명령을 실행한다.

## 5. 결과 보고

운영 브랜치, 버전 파일 목록, push 여부를 짧게 알린다. 팀원은 새로 clone한 뒤 이 스킬을 한 번
실행하면 같은 설정이 적용된다고 덧붙인다.
