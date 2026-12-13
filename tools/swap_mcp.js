// 실행 중인 MCP exe 는 덮어쓸 수 없어서: 옛 파일은 _지울것/ 으로 옮기고 새 파일을 넣음
const fs = require('fs');
const path = require('path');
const root = path.join(__dirname, '..');
const target = path.join(root, 'git_ledger_mcp.exe');
const built = path.join(root, 'mcp', 'git_ledger_mcp.exe');
if (fs.existsSync(target)) {
  const trash = path.join(root, '_지울것');
  fs.mkdirSync(trash, { recursive: true });
  fs.renameSync(target, path.join(trash, `git_ledger_mcp_old_${Date.now()}.exe`));
}
fs.renameSync(built, target);
console.log('swapped');
