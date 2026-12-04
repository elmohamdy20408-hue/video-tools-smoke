#!/usr/bin/env bash
set -o pipefail
# usage: ci.sh id repo licence category
ID="$1"; REPO="$2"; LIC="$3"; CAT="$4"
mkdir -p results work && cd work
export DEBIAN_FRONTEND=noninteractive
RES="$(cd .. && pwd)/results"; LOG="$RES/$ID.log"
: > "$LOG"
LEVEL="install-build"
sample() {
  command -v ffmpeg >/dev/null || sudo apt-get install -y -qq ffmpeg
  ffmpeg -loglevel error -y -f lavfi -i "testsrc=d=6:s=320x240:r=24" -f lavfi -i "sine=f=440:d=6" -shortest sample.mp4
  ffmpeg -loglevel error -y -f lavfi -i "sine=f=440:d=6" sample.wav
  ffmpeg -loglevel error -y -f lavfi -i "color=c=red:s=256x256:d=1" -frames:v 1 sample.png
  curl -fsSL -o jfk.wav https://github.com/ggml-org/whisper.cpp/raw/master/samples/jfk.wav
}
generic() {
  [ -d src ] || { echo "no clone"; return 1; }
  cd src
  if [ -f package.json ]; then
    npm install --no-audit --no-fund --ignore-scripts=false 2>&1 | tail -20
    ${NPMBUILD:-npm run build --if-present} 2>&1 | tail -20
  elif [ -f pyproject.toml ] || [ -f setup.py ]; then
    pip install -e . 2>&1 | tail -20
  elif [ -f requirements.txt ]; then
    pip install -r requirements.txt 2>&1 | tail -20
  elif [ -f CMakeLists.txt ]; then
    sudo apt-get install -y -qq qt6-base-dev qt6-multimedia-dev libmlt-dev >/dev/null 2>&1 || true
    cmake -B b -S . 2>&1 | tail -20 && cmake --build b -j2 2>&1 | tail -20
  elif [ -f Cargo.toml ]; then
    cargo build --release 2>&1 | tail -20
  elif [ -f gradlew ]; then
    chmod +x gradlew && ./gradlew --no-daemon tasks 2>&1 | tail -20
  else
    echo "no build system found: README/skill-only repo"; ls | head -30
  fi
}
t() { # explicit functional tests; return 99 if none
  case "$ID" in
  moviepy) sample; pip install -q moviepy && python - <<'P'
from moviepy import VideoFileClip
c=VideoFileClip("sample.mp4").subclipped(1,3); c.write_videofile("out.mp4",logger=None); print("ok",c.duration)
P
  test -s out.mp4;;
  pyscenedetect) sample; pip install -q "scenedetect[opencv]" && scenedetect -i sample.mp4 detect-content list-scenes;;
  ffmpeg) sample; ffmpeg -y -i sample.mp4 -vf "scale=160:120" out.mp4 && test -s out.mp4;;
  auto-editor) sample; pip install -q auto-editor && auto-editor sample.mp4 --margin 0.1sec -o out.mp4 && test -s out.mp4;;
  opentimelineio) pip install -q opentimelineio && python -c "
import opentimelineio as o
t=o.schema.Timeline(name='t');print(o.adapters.write_to_string(t,'otio_json')[:80])";;
  yt-dlp) pip install -q yt-dlp && yt-dlp --version && yt-dlp --simulate "https://download.blender.org/peach/bigbuckbunny_movies/BigBuckBunny_320x180.mp4";;
  rembg) sample; pip install -q "rembg[cpu,cli]" && rembg i sample.png out.png && test -s out.png;;
  whisper-cpp) git clone -q --depth 1 https://github.com/ggml-org/whisper.cpp w && cd w && cmake -B build >/dev/null && cmake --build build -j2 --config Release >/dev/null && sh models/download-ggml-model.sh tiny.en >/dev/null && ./build/bin/whisper-cli -m models/ggml-tiny.en.bin -f samples/jfk.wav -nt | tee o.txt; grep -qi "country" o.txt;;
  faster-whisper) sample; pip install -q faster-whisper && python -c "
from faster_whisper import WhisperModel
m=WhisperModel('tiny.en',compute_type='int8');s,_=m.transcribe('jfk.wav');t=' '.join(x.text for x in s);print(t);assert 'country' in t.lower()";;
  edge-tts) pip install -q edge-tts && edge-tts --text "hello from the smoke test" --write-media out.mp3 && test -s out.mp3;;
  demucs) sample; pip install -q demucs soundfile && python -m demucs -n htdemucs --two-stems=vocals -o out sample.wav && find out -name '*.wav' | head;;
  DeepFilterNet) sample; pip install -q torch torchaudio --index-url https://download.pytorch.org/whl/cpu && pip install -q deepfilternet && deepFilter sample.wav -o out && ls out;;
  speechbrain) pip install -q speechbrain && python -c "import speechbrain;print(speechbrain.__version__)";;
  asteroid) pip install -q asteroid && python -c "import asteroid;print(asteroid.__version__)";;
  manim) sudo apt-get install -y -qq libcairo2-dev libpango1.0-dev ffmpeg >/dev/null; pip install -q manim && printf 'from manim import *\nclass S(Scene):\n    def construct(self):\n        self.play(Create(Circle()))\n' > s.py && manim -ql s.py S && find media -name '*.mp4' | head -2;;
  remotion) mkdir r && cd r && npm init -y >/dev/null && npm i --silent remotion @remotion/cli react react-dom && mkdir src && printf 'import {registerRoot,Composition} from "remotion";\nconst C=()=>React.createElement("div",{style:{fontSize:80}},"hi");\nregisterRoot(()=>React.createElement(Composition,{id:"A",component:C,durationInFrames:30,fps:30,width:640,height:360}));\n' > src/index.jsx && sed -i '1i import React from "react";' src/index.jsx && npx remotion render src/index.jsx A out.mp4 && test -s out.mp4;;
  Real-ESRGAN) sample; pip install -q torch torchvision --index-url https://download.pytorch.org/whl/cpu && pip install -q realesrgan basicsr opencv-python 2>&1 | tail -3; python -c "import realesrgan;print('import ok')";;
  *) return 99;;
  esac
}
{
  echo "== clone $REPO"
  for i in 1 2; do git clone --depth 1 "https://github.com/$REPO" src && break; sleep 3; done
  echo "== licence file(s):"; ls src 2>/dev/null | grep -i -E 'licen|copying' | head -3
  t; rc=$?
  if [ $rc -eq 99 ]; then rc=0; generic; rc=$?; else echo functional > "$RES/$ID.level"; fi
  echo "== exit $rc"; [ $rc -eq 0 ]
} >> "$LOG" 2>&1
RC=$?
LEVEL=install-build; [ -f "$RES/$ID.level" ] && LEVEL=functional
# overall timeout guard
STATUS=pass; [ $RC -ne 0 ] && STATUS=fail
REASON=$(tail -6 "$LOG" | tr '\n"' ' ' | cut -c1-400)
printf '{"id":"%s","category":"%s","repo":"%s","licence":"%s","level":"%s","status":"%s","exit":%s,"reason_tail":"%s"}\n' "$ID" "$CAT" "$REPO" "$LIC" "$LEVEL" "$STATUS" "$RC" "$REASON" > "$RES/$ID.json"
echo "$ID $STATUS ($LEVEL)"; echo "| $ID | $CAT | $LEVEL | $STATUS |" >> "$GITHUB_STEP_SUMMARY"; echo "reason: $(tail -4 "$LOG" | tr '|\n' '  ' | cut -c1-300)" >> "$GITHUB_STEP_SUMMARY"
exit 0
