@echo off
chcp 65001 >nul
cd /d "%~dp0"
rem HandVR 폴더를 GitHub (RoomMakers/PlayPrompt) 에 커밋하고 푸시한다.
rem API 키(ai\api_key.txt, ai\gemini_key.txt)는 .gitignore 로 빠진다.

where git >nul 2>nul || (echo [오류] Git 이 없습니다. https://git-scm.com 에서 설치한 뒤 다시 실행하세요. & pause & exit /b 1)

git config user.name >nul 2>nul || (
  echo [안내] Git 사용자 이름이 설정되어 있지 않습니다. 아래 두 줄을 먼저 실행하세요:
  echo   git config --global user.name "이름"
  echo   git config --global user.email "GitHub 이메일"
  pause & exit /b 1
)

if not exist .git (
  git init
  git branch -M main
  git remote add origin https://github.com/RoomMakers/PlayPrompt.git
)

git add -A
echo.
echo ==== 올라갈 파일 (api_key.txt 가 없어야 정상) ====
git status --short
echo.
git commit -m "HandVR: Claude Code 에이전트, 공 담는 상자, 농구대/농구공, 벽 점수판"

rem 저장소에 이미 파일이 있으면 합친 뒤 푸시 (비어 있으면 이 단계는 그냥 넘어감)
git pull origin main --allow-unrelated-histories --no-edit 2>nul
git push -u origin main
if errorlevel 1 (
  echo.
  echo [오류] 푸시에 실패했습니다. 위 메시지를 Claude 에게 보내주세요.
) else (
  echo.
  echo 완료: https://github.com/RoomMakers/PlayPrompt
)
pause
