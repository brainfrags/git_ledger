// app/build/web 을 brainfrags/git_ledger 의 gh-pages 브랜치로 올림 (GitHub Pages)
const { execSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const src = path.join(__dirname, '..', 'app', 'build', 'web');
const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'git_ledger_pages_'));
fs.cpSync(src, tmp, { recursive: true });
fs.writeFileSync(path.join(tmp, '.nojekyll'), '');
const run = (c) => execSync(c, { cwd: tmp, stdio: 'inherit' });
run('git init -q -b gh-pages');
run('git add -A');
run('git commit -q -m "deploy web" -m "Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>" -m "Claude-Session: https://claude.ai/code/session_01AujRKxchvUzG2o5XwPCNHt"');
run('git push -f https://github.com/brainfrags/git_ledger.git gh-pages');
fs.rmSync(tmp, { recursive: true, force: true });
console.log('deployed → https://brainfrags.github.io/git_ledger/');
