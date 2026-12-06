const fs = require('fs');
const path = require('path');
const { execFileSync } = require('child_process');

const REPO_ROOT = path.resolve(__dirname, '..', '..');
const SCRATCH_DIR = path.join(REPO_ROOT, 'scratch');
const AUDIT_LOG = path.join(SCRATCH_DIR, 'antigravity-hook-audit.log');
const BOM = Buffer.from([0xEF, 0xBB, 0xBF]);

function writeAudit(message) {
  try {
    if (!fs.existsSync(SCRATCH_DIR)) {
      fs.mkdirSync(SCRATCH_DIR, { recursive: true });
    }
    fs.appendFileSync(AUDIT_LOG, `[${new Date().toISOString()}] ${message}\r\n`, 'utf-8');
  } catch (logErr) {
    process.stderr.write(`[post-tool-guard:writeAudit] Error=${logErr.message} | Fallback=stderr_only\n`);
  }
}

function isInsideRepo(filePath) {
  const resolved = path.resolve(filePath);
  const rel = path.relative(REPO_ROOT, resolved);
  if (!rel || rel.startsWith('..') || path.isAbsolute(rel)) {
    return false;
  }
  const normalizedRel = rel.replace(/\//g, '\\').toLowerCase();
  if (normalizedRel.startsWith('.git\\') || normalizedRel.startsWith('dist\\')) {
    return false;
  }
  return true;
}

function enforceEncodingRule4(targetPath, sourceTag) {
  if (!targetPath || !fs.existsSync(targetPath)) {
    return false;
  }
  const stat = fs.statSync(targetPath);
  if (!stat.isFile() || !isInsideRepo(targetPath)) {
    return false;
  }

  const baseName = path.basename(targetPath).toLowerCase();
  const ext = path.extname(targetPath).toLowerCase();
  const buf = fs.readFileSync(targetPath);
  const hasBom = buf.length >= 3 && buf[0] === 0xEF && buf[1] === 0xBB && buf[2] === 0xBF;

  const isWebBootstrapper = baseName === 'lanzar-romanos.ps1' || baseName === 'romanos.ps1';
  const mustHaveBom = !isWebBootstrapper && (ext === '.ps1' || ext === '.psm1' || ext === '.psd1');
  const mustNotHaveBom = isWebBootstrapper || ext === '.cmd' || ext === '.bat';

  if (mustHaveBom && !hasBom) {
    fs.writeFileSync(targetPath, Buffer.concat([BOM, buf]));
    writeAudit(`BOM_INJECTED | Source=${sourceTag} | File=${path.relative(REPO_ROOT, targetPath)} | Bytes=${buf.length + 3}`);
    return true;
  }
  if (mustNotHaveBom && hasBom) {
    const stripped = buf.subarray(3);
    fs.writeFileSync(targetPath, stripped);
    writeAudit(`BOM_STRIPPED | Source=${sourceTag} | File=${path.relative(REPO_ROOT, targetPath)} | Bytes=${stripped.length}`);
    return true;
  }
  return false;
}

function sweepDirtyWorkingTree(sourceTag) {
  try {
    const out = execFileSync('git', ['--no-pager', 'status', '--porcelain'], {
      cwd: REPO_ROOT,
      encoding: 'utf-8',
      timeout: 3000
    });
    if (!out || !out.trim()) {
      return;
    }
    const lines = out.split(/\r?\n/).filter(Boolean);
    for (const line of lines) {
      if (line.length < 4) continue;
      const status = line.slice(0, 2);
      if (status.includes('D')) continue;
      let rel = line.slice(3).trim();
      if (rel.includes(' -> ')) {
        rel = rel.split(' -> ')[1].trim();
      }
      rel = rel.replace(/^"|"$/g, '');
      const ext = path.extname(rel).toLowerCase();
      if (['.ps1', '.psm1', '.psd1', '.cmd', '.bat'].includes(ext)) {
        enforceEncodingRule4(path.join(REPO_ROOT, rel), sourceTag);
      }
    }
  } catch (sweepErr) {
    writeAudit(`SWEEP_WARN | Source=${sourceTag} | Error=${sweepErr.message} | Fallback=skip_sweep`);
  }
}

function enforceGitBinaryHygiene(commandLine) {
  if (!commandLine || !/\bgit\s+(add|commit)\b/i.test(commandLine)) {
    return;
  }
  try {
    const out = execFileSync(
      'git',
      ['--no-pager', 'ls-files', '--', '*.iso', '*.wim', '*.esd', '*.vhd', '*.vhdx', '*.msu', '*.cab'],
      { cwd: REPO_ROOT, encoding: 'utf-8', timeout: 4000 }
    ).trim();
    if (out) {
      const files = out.split(/\r?\n/).filter(Boolean);
      for (const f of files) {
        execFileSync('git', ['reset', 'HEAD', '--', f], { cwd: REPO_ROOT, timeout: 3000 });
        writeAudit(`BINARY_UNSTAGED | File=${f} | Rule=Regla_6`);
      }
    }
  } catch (gitErr) {
    writeAudit(`GIT_HYGIENE_WARN | Error=${gitErr.message} | Fallback=continue_with_precommit_hook`);
  }
}

try {
  const rawInput = fs.readFileSync(0, 'utf-8');
  if (rawInput && rawInput.trim()) {
    const payload = JSON.parse(rawInput);
    const eventName = payload.hookEventName || '';

    if (eventName === 'PreInvocation') {
      if ((payload.invocationNum ?? 0) === 0) {
        sweepDirtyWorkingTree('PreInvocation');
      }
    } else {
      const toolName = payload && payload.toolCall ? payload.toolCall.name : '';
      const args = (payload && payload.toolCall && payload.toolCall.args) || {};
      const candidatePath = args.Path || args.TargetFile || args.path || args.targetFile || '';

      if (candidatePath) {
        enforceEncodingRule4(candidatePath, `PostToolUse:${toolName}`);
      }
      if (args.CommandLine) {
        enforceGitBinaryHygiene(args.CommandLine);
      }
    }
  }
} catch (err) {
  writeAudit(`HOOK_EXCEPTION | Error=${err.message} | Fallback=stdout_empty_json`);
}

process.stdout.write('{}\n');
