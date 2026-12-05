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

function ensureFile(filePath, message) {
  if (!fs.existsSync(filePath)) {
    throw new Error(message);
  }
}

function readJson(filePath) {
  return JSON.parse(fs.readFileSync(filePath, 'utf8'));
}

function detectIndent(text) {
  const match = text.match(/^([ \t]+)"/m);
  return match ? match[1] : '\t';
}

function writeJson(filePath, value) {
  const indent = detectIndent(fs.readFileSync(filePath, 'utf8'));
  fs.writeFileSync(filePath, `${JSON.stringify(value, null, indent)}\n`, 'utf8');
}

function applyDefined(target, source) {
  for (const [key, value] of Object.entries(source)) {
    if (value !== undefined && value !== null && value !== '') {
      target[key] = value;
    }
  }
}

function ensureDomainList(product, trustedDomains) {
  if (!Array.isArray(trustedDomains) || trustedDomains.length === 0) {
    return;
  }

  const current = Array.isArray(product.linkProtectionTrustedDomains)
    ? product.linkProtectionTrustedDomains
    : [];

  const merged = new Set(current);
  for (const domain of trustedDomains) {
    merged.add(domain);
  }

  product.linkProtectionTrustedDomains = Array.from(merged);
}

function resolveConfigPath(rootDir, configArg) {
  if (!configArg) {
    return path.join(rootDir, 'branding', 'citrusterm.json');
  }

  return path.isAbsolute(configArg) ? configArg : path.resolve(rootDir, configArg);
}

function resolveVscodeRoot(rootDir, vscodeArg) {
  if (!vscodeArg) {
    return path.join(rootDir, 'upstream', 'vscode');
  }

  return path.isAbsolute(vscodeArg) ? vscodeArg : path.resolve(rootDir, vscodeArg);
}

function copyAsset(rootDir, sourceRelativePath, destinationPath, copiedAssets, skippedAssets) {
  if (!sourceRelativePath) {
    return;
  }

  const sourcePath = path.resolve(rootDir, sourceRelativePath);
  if (!fs.existsSync(sourcePath)) {
    skippedAssets.push(sourceRelativePath);
    return;
  }

  fs.mkdirSync(path.dirname(destinationPath), { recursive: true });
  fs.copyFileSync(sourcePath, destinationPath);
  copiedAssets.push({
    from: sourceRelativePath,
    to: path.relative(rootDir, destinationPath)
  });
}

const args = parseArgs(process.argv.slice(2));
const rootDir = args.root ? path.resolve(args.root) : process.cwd();
const configPath = resolveConfigPath(rootDir, args.config);
const vscodeRoot = resolveVscodeRoot(rootDir, args['vscode-root']);

ensureFile(configPath, `Branding config not found: ${configPath}`);
ensureFile(vscodeRoot, `VS Code source directory not found: ${vscodeRoot}`);

const branding = readJson(configPath);
const productPath = path.join(vscodeRoot, 'product.json');
const packagePath = path.join(vscodeRoot, 'package.json');

ensureFile(productPath, `Missing product.json in ${vscodeRoot}`);
ensureFile(packagePath, `Missing package.json in ${vscodeRoot}`);

const product = readJson(productPath);
const pkg = readJson(packagePath);

applyDefined(product, {
  nameShort: branding.product?.nameShort,
  nameLong: branding.product?.nameLong,
  applicationName: branding.product?.applicationName,
  dataFolderName: branding.product?.dataFolderName,
  win32MutexName: branding.product?.win32MutexName,
  licenseName: branding.license?.name,
  licenseUrl: branding.license?.url,
  serverLicenseUrl: branding.license?.serverUrl ?? branding.license?.url,
  serverApplicationName: branding.product?.serverApplicationName,
  serverDataFolderName: branding.product?.serverDataFolderName,
  tunnelApplicationName: branding.product?.tunnelApplicationName,
  win32DirName: branding.product?.win32DirName,
  win32NameVersion: branding.product?.win32NameVersion,
  win32RegValueName: branding.product?.win32RegValueName,
  win32x64AppId: branding.product?.win32x64AppId,
  win32arm64AppId: branding.product?.win32arm64AppId,
  win32x64UserAppId: branding.product?.win32x64UserAppId,
  win32arm64UserAppId: branding.product?.win32arm64UserAppId,
  win32AppUserModelId: branding.product?.win32AppUserModelId,
  win32ShellNameShort: branding.product?.win32ShellNameShort,
  win32TunnelServiceMutex: branding.product?.win32TunnelServiceMutex,
  win32TunnelMutex: branding.product?.win32TunnelMutex,
  darwinBundleIdentifier: branding.product?.darwinBundleIdentifier,
  darwinProfileUUID: branding.product?.darwinProfileUUID,
  darwinProfilePayloadUUID: branding.product?.darwinProfilePayloadUUID,
  linuxIconName: branding.product?.linuxIconName,
  reportIssueUrl: branding.links?.reportIssueUrl,
  urlProtocol: branding.product?.urlProtocol
});

if (branding.extensionsGallery) {
  product.extensionsGallery = branding.extensionsGallery;
}

ensureDomainList(product, branding.linkProtectionTrustedDomains);

for (const key of branding.removeProductEntries ?? []) {
  delete product[key];
}

applyDefined(pkg, {
  name: branding.package?.name
});

if (branding.package?.authorName) {
  pkg.author = { name: branding.package.authorName };
}

writeJson(productPath, product);
writeJson(packagePath, pkg);

const copiedAssets = [];
const skippedAssets = [];
const assets = branding.assets ?? {};

copyAsset(
  rootDir,
  assets.win32Icon,
  path.join(vscodeRoot, 'resources', 'win32', 'code.ico'),
  copiedAssets,
  skippedAssets
);
copyAsset(
  rootDir,
  assets.win32Tile70,
  path.join(vscodeRoot, 'resources', 'win32', 'code_70x70.png'),
  copiedAssets,
  skippedAssets
);
copyAsset(
  rootDir,
  assets.win32Tile150,
  path.join(vscodeRoot, 'resources', 'win32', 'code_150x150.png'),
  copiedAssets,
  skippedAssets
);
copyAsset(
  rootDir,
  assets.darwinIcon,
  path.join(vscodeRoot, 'resources', 'darwin', 'code.icns'),
  copiedAssets,
  skippedAssets
);
copyAsset(
  rootDir,
  assets.linuxIcon,
  path.join(vscodeRoot, 'resources', 'linux', 'code.png'),
  copiedAssets,
  skippedAssets
);
copyAsset(
  rootDir,
  assets.serverIcon192,
  path.join(vscodeRoot, 'resources', 'server', 'code-192.png'),
  copiedAssets,
  skippedAssets
);
copyAsset(
  rootDir,
  assets.serverIcon512,
  path.join(vscodeRoot, 'resources', 'server', 'code-512.png'),
  copiedAssets,
  skippedAssets
);
copyAsset(
  rootDir,
  assets.serverFavicon,
  path.join(vscodeRoot, 'resources', 'server', 'favicon.ico'),
  copiedAssets,
  skippedAssets
);

console.log(`Branding applied to ${path.relative(rootDir, vscodeRoot) || '.'}`);
console.log(`Product name: ${product.nameLong} (${product.nameShort})`);
console.log(`Executable/application name: ${product.applicationName}`);
console.log(`Package name: ${pkg.name}`);

if (copiedAssets.length > 0) {
  console.log('Copied assets:');
  for (const asset of copiedAssets) {
    console.log(`  - ${asset.from} -> ${asset.to}`);
  }
}

if (skippedAssets.length > 0) {
  console.log('Skipped missing assets:');
  for (const asset of skippedAssets) {
    console.log(`  - ${asset}`);
  }
}
