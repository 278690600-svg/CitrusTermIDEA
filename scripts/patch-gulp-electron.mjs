#!/usr/bin/env node

import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';

function parseArgs(argv) {
  const args = {};

  for (let index = 0; index < argv.length; index += 1) {
    const token = argv[index];
    if (!token.startsWith('--')) {
      continue;
    }

    const key = token.slice(2);
    const value = argv[index + 1];
    if (!value || value.startsWith('--')) {
      args[key] = true;
      continue;
    }

    args[key] = value;
    index += 1;
  }

  return args;
}

const args = parseArgs(process.argv.slice(2));
const rootDir = path.resolve(args.root ?? path.join(import.meta.dirname, '..'));
const vscodeRoot = path.resolve(args['vscode-root'] ?? path.join(rootDir, 'upstream', 'vscode'));
const gulpElectronPath = path.join(vscodeRoot, 'node_modules', '@vscode', 'gulp-electron', 'src', 'win32.js');

if (process.platform !== 'win32') {
  console.log('Not running on Windows; @vscode/gulp-electron patch is not needed.');
  process.exit(0);
}

if (!fs.existsSync(gulpElectronPath)) {
  console.log(`@vscode/gulp-electron is not installed at ${gulpElectronPath}; skipping patch.`);
  process.exit(0);
}

const windowsSdkDir = 'C:\\Program Files (x86)\\Windows Kits\\10\\bin\\';

function findSignTool() {
  if (!fs.existsSync(windowsSdkDir)) {
    return undefined;
  }

  for (const version of fs.readdirSync(windowsSdkDir)) {
    for (const arch of ['x64', 'x86']) {
      const candidate = path.join(windowsSdkDir, version, arch, 'signtool.exe');
      if (fs.existsSync(candidate)) {
        return candidate;
      }
    }
  }

  return undefined;
}

if (findSignTool()) {
  console.log('Windows SDK found; @vscode/gulp-electron does not need the unsigned-build fallback.');
  process.exit(0);
}

const source = fs.readFileSync(gulpElectronPath, 'utf8');
const eol = source.includes('\r\n') ? '\r\n' : '\n';
const toEol = (text) => text.split('\n').join(eol);

const originalBlock = toEol(`    // Remove codesignature before editing exe file
    const signToolPath = getSignTool();
    const {error} = spawnSync(signToolPath, ["remove", "/s", tempPath]);
    if (error) {
      return cb(error);
    }`);

const patchedBlock = toEol(`    // Remove codesignature before editing exe file. The signature is optional
    // for local unsigned builds, so keep going when no Windows SDK is present.
    let signToolPath;
    try {
      signToolPath = getSignTool();
    } catch {
      signToolPath = undefined;
    }
    if (signToolPath) {
      const {error} = spawnSync(signToolPath, ["remove", "/s", tempPath]);
      if (error) {
        return cb(error);
      }
    }`);

if (source.includes(patchedBlock)) {
  console.log('@vscode/gulp-electron already has the unsigned-build fallback.');
  process.exit(0);
}

if (!source.includes(originalBlock)) {
  throw new Error(
    `Unable to patch ${gulpElectronPath}. ` +
    'The @vscode/gulp-electron source layout changed; update scripts/patch-gulp-electron.mjs or install the Windows SDK.'
  );
}

fs.writeFileSync(gulpElectronPath, source.replace(originalBlock, patchedBlock), 'utf8');
console.log('Patched @vscode/gulp-electron to allow unsigned local builds without a Windows SDK.');
