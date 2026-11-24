# PlayPrompt 작업 규칙

팀 **RoomMakers** (2명)가 이 저장소를 함께 관리하는 규칙입니다.
핵심은 하나입니다: **`main` 에 직접 올리지 않는다. 브랜치 → PR → 확인 → `main`.**

---

## 1. 브랜치 규칙

### 1-1. `main` 브랜치
- `main` 은 **언제 실행해도 돌아가는 상태**만 둡니다. (발표·시연은 항상 `main` 으로)
- `main` 에 직접 `push` 하지 않습니다. 모든 변경은 PR(Pull Request)로만 들어갑니다.
- 이 저장소는 비공개(Private)라서 GitHub 가 `main` 직접 push 를 **막아 주지 않습니다.**
  → 실수 방지를 위해 각자 PC 에서 (저장소 폴더 안에서) 아래 명령을 한 번 실행해 두세요.
  `main` 에 있는 채로 `git push` 하면 거절됩니다. (`git push origin main` 처럼 직접 이름을 쓰면 막히지 않으니 쓰지 마세요)
  ```bash
  git config branch.main.pushRemote no_push
  ```
  (실수로 `main` 에 커밋했다면: `git switch -c feat/이름` 으로 브랜치를 새로 만든 뒤 그 브랜치를 push)

### 1-2. 작업 브랜치 이름
`종류/짧은-설명` 형식, 영어 소문자와 `-` 만 사용합니다.

| 종류 | 언제 | 예시 |
|---|---|---|
| `feat/` | 새 기능 | `feat/basketball-hoop`, `feat/mole-target` |
| `fix/` | 버그 수정 | `fix/hammer-double-hit` |
| `docs/` | 문서만 수정 | `docs/run-guide` |
| `refactor/` | 동작은 그대로, 코드 정리 | `refactor/render-split` |
| `chore/` | 설정·파일 정리 (`.gitignore` 등) | `chore/gitignore-venv` |

- 브랜치 하나 = 작업 하나. 여러 기능을 한 브랜치에 섞지 않습니다.
- 머지가 끝난 브랜치는 삭제합니다. (GitHub 에서 PR 머지 후 *Delete branch*)

---

## 2. 작업 순서

```bash
# 1) 최신 main 받기
git switch main
git pull

# 2) 작업 브랜치 만들기
git switch -c feat/basketball-hoop

# 3) 작업 → 커밋 (자주, 작게)
git add <파일>
git commit -m "feat: 농구대 생성 행동(add_hoop) 추가"

# 4) 브랜치를 GitHub 에 올리기
git push -u origin feat/basketball-hoop

# 5) GitHub 에서 PR 만들기 (base: main ← compare: feat/basketball-hoop)
# 6) 팀원이 확인·승인 → 머지 → 브랜치 삭제
```

작업 중에 `main` 이 바뀌었으면, 내 브랜치에 먼저 반영하고 다시 확인합니다.

```bash
git switch main && git pull
git switch feat/basketball-hoop
git merge main        # 충돌이 나면 여기서 해결하고 다시 실행 확인
```

---

## 3. 커밋 메시지 규칙

```
<종류>: <무엇을 했는지 한 줄 (한국어 OK)>
```

| 종류 | 뜻 |
|---|---|
| `feat` | 기능 추가 |
| `fix` | 버그 수정 |
| `docs` | 문서 |
| `refactor` | 코드 정리 (동작 변화 없음) |
| `style` | 들여쓰기·줄바꿈 등 형식만 |
| `chore` | 설정, 파일 이동, 기타 |

예시
```
feat: 망치로 두더지 맞히면 점수 +1
fix: 손을 놓쳤을 때 망치가 튀는 문제 수정
docs: 맥 실행 방법 추가
```

- 한 커밋에는 한 가지 변경만 담습니다.
- "수정", "ㅇㅇ", "final" 같은 메시지는 쓰지 않습니다.

---

## 4. PR(Pull Request) 규칙

### 4-1. PR 만들 때
- 제목은 커밋 규칙과 같은 형식: `feat: 농구대 생성 기능`
- PR 템플릿(자동으로 뜸)의 항목을 채웁니다: **무엇을 바꿨는지 / 어떻게 확인했는지 / 체크리스트**
- 화면이 바뀌는 작업은 **스크린샷이나 짧은 영상**을 붙입니다.
- PR 은 작게. 한 PR 에 파일이 너무 많으면 나눕니다.

### 4-2. "오류 없음"의 기준 (머지 전에 꼭 확인)
- [ ] Processing 에서 스케치를 열고 ▶ 실행 → **콘솔에 빨간 에러 없음**
- [ ] AI 에이전트(`agent_server.py`)를 켜고 명령 2~3개 입력 → 정상 동작
- [ ] 손 트래커(`hand_server.py`)를 켜고 손 인식 → 정상 동작 (손 관련 작업일 때)
- [ ] 기존 기능(걷기, 공 집기/던지기, 망치, 리셋)이 그대로 동작
- [ ] GitHub 의 자동 검사(**check**)가 초록색 ✅
- [ ] API 키·비밀번호·개인 파일이 포함되지 않음

### 4-3. 리뷰와 머지
- **PR 을 만든 사람이 아닌 다른 팀원 1명**이 확인하고 *Approve* 합니다.
  - 리뷰하는 사람도 가능하면 브랜치를 받아서 직접 실행해 봅니다.
    ```bash
    git fetch
    git switch feat/basketball-hoop
    ```
- 승인 + 자동 검사 통과 후 **Squash and merge** 로 머지합니다. (`main` 기록이 PR 단위로 깔끔하게 남음)
- 머지 후 브랜치 삭제.
- 리뷰는 되도록 **24시간 안에**. 급하면 메신저로 알려 주기.

---

## 5. 이슈(할 일) 관리
- 할 일·버그는 GitHub **Issues** 에 등록합니다. (템플릿: 기능 제안 / 버그 신고)
- 맡은 사람은 *Assignees* 에 자기 이름을 넣습니다. → 둘이 같은 걸 동시에 만들지 않기 위해
- PR 설명에 `Closes #이슈번호` 를 쓰면 머지될 때 이슈가 자동으로 닫힙니다.

---

## 6. 올리면 안 되는 것
- **API 키 파일** (`api_key.txt`, `gemini_key.txt`, `.env`) — 실수로 올렸으면 바로 팀원에게 알리고 키를 폐기·재발급
- 파이썬 가상환경 (`.venv/`), 로그 (`*.log`), 빌드 결과물 (`.build/`, `*.class`)
- 각자 PC 설정 (`camera_index.txt`), `.DS_Store`
- 큰 모델 파일 (`*.task`) — 실행할 때 자동으로 내려받음

→ 이미 `.gitignore` 에 들어 있습니다. `git add .` 전에 `git status` 로 한 번 확인하세요.

---

## 7. 맥 ↔ 윈도우 같이 쓰기
- 줄바꿈은 `.gitattributes` 로 맞춰 둡니다. (`.cmd` 는 윈도우식, 나머지는 리눅스식)
- 실행 파일: 윈도우는 `*.cmd`, 맥은 `*.command`. 하나를 바꾸면 **다른 쪽도 같이** 바꿉니다.
- 경로에 `\` 대신 `/` 를 쓰거나 파이썬 `Path` 를 사용합니다.

---

## 8. 충돌이 났을 때
1. 당황하지 말고 `git status` 로 충돌 파일 확인
2. 파일 안의 `<<<<<<<`, `=======`, `>>>>>>>` 부분을 보고 남길 코드를 정리
3. 애매하면 **혼자 지우지 말고 팀원에게 물어보기**
4. 정리 후 다시 실행 확인 → `git add` → `git commit`

같은 파일(특히 `HandVR.pde`, `Render.pde`, `agent_server.py`)을 동시에 크게 고칠 때는 미리 말하고 시작합니다.
