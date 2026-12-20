import { spawnSync } from 'node:child_process';
if (process.platform !== 'win32') {
  console.error('Install Roblox Studio from https://create.roblox.com/docs/studio/setup on a supported desktop OS.');
  process.exitCode = 1;
} else {
  // Explicit opt-in task. Do not silently accept third-party package agreements.
  const result = spawnSync('winget', ['install', '--exact', '--id', 'Roblox.RobloxStudio', '--source', 'winget'], {stdio:'inherit',windowsHide:true});
  if (result.error) { console.error(result.error.message); process.exitCode=1; }
  else if (result.status !== 0) { console.error('WinGet failed. Check Studio installation or use the official installer.'); process.exitCode=1; }
  else console.log('Open Studio, sign in, enable its MCP server and connect Claude Code/Codex using the official Quick Connect instructions.');
}
