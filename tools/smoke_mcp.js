// MCP exe 를 임시 로컬 폴더로 띄워서 도구 몇 개를 실제로 불러 봄 (진짜 데이터는 안 건드림)
const { spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const home = fs.mkdtempSync(path.join(os.tmpdir(), 'ledger_smoke_'));
fs.writeFileSync(path.join(home, '.git_ledger.json'), JSON.stringify({ local: path.join(home, 'data_root') }));
const exe = path.join(__dirname, '..', 'git_ledger_mcp.exe');
const p = spawn(exe, [], { env: { ...process.env, USERPROFILE: home, HOME: home } });
const reqs = [
  { method: 'initialize', params: {} },
  { method: 'tools/list' },
  { method: 'tools/call', params: { name: 'quick_add', arguments: { lines: ['붕3', '어제 다이소 12', '동네빵집 7', '편의점 680엔'] } } },
  { method: 'tools/call', params: { name: 'month_summary', arguments: {} } },
];
let buf = '', got = 0;
p.stdout.on('data', (d) => {
  buf += d;
  let i;
  while ((i = buf.indexOf('\n')) >= 0) {
    const line = buf.slice(0, i); buf = buf.slice(i + 1);
    const j = JSON.parse(line);
    const r = j.result || j.error;
    const text = r.content ? r.content[0].text : JSON.stringify(r).slice(0, 300);
    console.log(`#${j.id}`, r.tools ? `tools: ${r.tools.map((t) => t.name).join(', ')}` : text.slice(0, 600));
    if (++got === reqs.length) { p.kill(); fs.rmSync(home, { recursive: true, force: true }); process.exit(0); }
  }
});
p.stderr.on('data', (d) => process.stderr.write(d));
reqs.forEach((r, i) => p.stdin.write(JSON.stringify({ jsonrpc: '2.0', id: i + 1, ...r }) + '\n'));
setTimeout(() => { console.log('timeout'); p.kill(); process.exit(1); }, 15000);
