// Git Ledger 실행 (터미널과 분리해서)
const { spawn } = require('child_process');
const path = require('path');
const exe = path.join(__dirname, '..', 'app', 'build', 'windows', 'x64', 'runner', 'Release', 'git_ledger.exe');
spawn(exe, [], { detached: true, stdio: 'ignore' }).unref();
console.log('launched');
