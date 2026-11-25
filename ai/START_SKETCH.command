#!/bin/zsh
# 맥용: Processing 스케치(HandVR) 실행 (더블클릭)
# Processing 은 HandVR.pde 가 "HandVR" 라는 폴더 안에 있어야 실행된다.
# 저장소 폴더 이름(PlayPrompt)을 바꾸지 않도록, 임시 폴더에 HandVR 라는 바로가기(링크)를 만들어 그걸로 실행한다.
cd "$(dirname "$0")/.."
REPO="$PWD"
LINKDIR="${TMPDIR:-/tmp}/PlayPrompt_sketch"
mkdir -p "$LINKDIR"
ln -sfn "$REPO" "$LINKDIR/HandVR"
P=/Applications/Processing.app/Contents/MacOS/Processing
if [ ! -x "$P" ]; then
  echo "Processing 이 /Applications 에 없습니다. Enter = 닫기"
  read
  exit 1
fi
echo "스케치 실행 중... (창을 닫으면 끝)"
"$P" cli --sketch="$LINKDIR/HandVR" --output="$LINKDIR/build" --force --run
