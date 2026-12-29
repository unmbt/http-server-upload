#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]:-$0}")"

PID=""
cleanup() {
  local rv=$?
  rm -rf tmp0 tmp1 tmp2 tmp3 tmp4
  if [[ -n "$PID" ]]; then
    kill -s SIGINT "$PID" 2>/dev/null || true
  fi
  if [[ $rv -ne 0 ]]; then
    echo -e "\n----- Error -----\n"
  fi
}
trap cleanup EXIT

echo "----- Build MoonBit Native binary -----"
(cd .. && moon build --target native --release)

BIN="../_build/native/release/build/cmd/http-server-upload/http-server-upload.exe"
if [[ ! -f "$BIN" ]]; then
  BIN="../_build/native/release/build/cmd/http-server-upload/http-server-upload"
fi

echo -e "\n----- Create fixture files -----\n"
mkdir -p tmp0 tmp1 tmp2 tmp4
echo "This is a test!" > tmp1/file.txt
dd if=/dev/urandom of=tmp1/file.bin bs=1024 count=64 2>/dev/null
echo "ok"

echo -e "\n----- Start MoonBit Native server -----\n"
export UPLOAD_TMP_DIR=./tmp0/
export TOKEN=test-token
export ENABLE_FOLDER_CREATION=true
export PORT=8080
export DISABLE_AUTO_PORT=true
"$BIN" &
PID=$!
sleep 1

echo -e "\n----- Upload multiple files -----\n"
curl -fsS \
  -F "uploads=@tmp1/file.txt" \
  -F "uploads=@tmp1/file.bin" \
  -F "path=tmp2" \
  -F "token=$TOKEN" \
  http://localhost:8080/upload
echo

echo -e "\n----- Upload piped data -----\n"
cat tmp1/file.txt | curl -fsS \
  -F "uploads=@-;filename=piped.txt;type=text/plain" \
  -F "path=tmp2" \
  -F "token=$TOKEN" \
  http://localhost:8080/upload
echo

cat tmp1/file.bin | curl -fsS \
  -F "uploads=@-;filename=piped.bin;type=application/octet-stream" \
  -F "path=tmp2" \
  -F "token=$TOKEN" \
  http://localhost:8080/upload
echo

echo -e "\n----- Upload files with folder creation -----\n"
curl -fsS \
  -F "uploads=@tmp1/file.txt" \
  -F "path=tmp3" \
  -F "token=$TOKEN" \
  http://localhost:8080/upload
echo

echo -e "\n----- Upload files with traversal paths in filenames -----\n"
cat tmp1/file.txt | curl -fsS \
  -F "uploads=@-;filename=../parent.txt;type=text/plain" \
  -F "path=tmp4" \
  -F "token=$TOKEN" \
  http://localhost:8080/upload
echo

cat tmp1/file.txt | curl -fsS \
  -F "uploads=@-;filename=sub/sub.txt;type=text/plain" \
  -F "path=tmp4" \
  -F "token=$TOKEN" \
  http://localhost:8080/upload
echo

echo -e "\n----- Verify token rejection (401) -----\n"
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" \
  -F "uploads=@tmp1/file.txt" \
  -F "token=wrong-token" \
  http://localhost:8080/upload)
[[ "$HTTP_CODE" == "401" ]] && echo "401 token check ok"

echo -e "\n----- Verify uploaded file byte equality -----\n"
cmp tmp1/file.txt tmp2/file.txt && echo "file.txt ok"
cmp tmp1/file.bin tmp2/file.bin && echo "file.bin ok"
cmp tmp1/file.txt tmp2/piped.txt && echo "piped.txt ok"
cmp tmp1/file.bin tmp2/piped.bin && echo "piped.bin ok"
cmp tmp1/file.txt tmp3/file.txt && echo "file.txt with folder creation ok"
cmp tmp1/file.txt tmp4/parent.txt && echo "parent.txt with path stripped ok"
cmp tmp1/file.txt tmp4/sub.txt && echo "sub.txt with path stripped ok"

echo -e "\n----- All checks passed -----\n"
