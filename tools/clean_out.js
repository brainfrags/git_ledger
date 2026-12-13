// 빌드 산출물 폴더를 지움 (이 PC에선 flutter 가 기존 파일을 덮어쓰지 못해 빌드가 실패함)
const fs = require('fs');
const path = require('path');
for (const rel of process.argv.slice(2)) {
  fs.rmSync(path.join(__dirname, '..', 'app', 'build', rel), { recursive: true, force: true });
}
