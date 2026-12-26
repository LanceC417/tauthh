// 未签名构建脚本：用假的 DevEco 在临时仓库里真实执行脚本，确认本机签名资料不会被复制，也不会误删目录。
// 运行：node --test tools/buildScripts.test.mjs
import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { chmodSync, cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, realpathSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { after, test } from 'node:test';

const REPO = fileURLToPath(new URL('..', import.meta.url));
const base = realpathSync(mkdtempSync(join(tmpdir(), 'tauthh-script-')));
after(() => rmSync(base, { recursive: true, force: true }));

function put(root, path, text = 'x') {
  mkdirSync(dirname(join(root, path)), { recursive: true });
  writeFileSync(join(root, path), text);
}

function fixture(name) {
  const root = join(base, name, 'repo');
  mkdirSync(root, { recursive: true });
  cpSync(join(REPO, 'scripts'), join(root, 'scripts'), { recursive: true });
  cpSync(join(REPO, '.gitignore'), join(root, '.gitignore'));
  put(root, 'app/AppScope/app.json5', '{ "app": { "versionCode": 1, "versionName": "0.0.1" } }');
  put(root, 'app/build-profile.example.json5', '{}');
  put(root, 'app/entry/build-profile.json5', '{}');
  put(root, 'app/entry/src/tracked.ets');
  put(root, 'app/entry/src/removed.ets');
  execFileSync('git', ['init', '-q'], { cwd: root });
  execFileSync('git', ['add', '-A'], { cwd: root });
  // 未提交的新文件也要参与构建；已从工作区删掉的文件不影响复制。
  put(root, 'app/entry/src/uncommitted file.ets');
  rmSync(join(root, 'app/entry/src/removed.ets'));
  for (const secret of ['app/.sign/sign-config.json5', 'app/sign-config.json5', 'app/key.csr', 'app/key.p12',
    'app/build-profile.json5', '.workbuddy/a', '.qoder/a', '.tmp-r1.jpeg', 'app/.npm-cache/a', 'app/.hvigor-home/a']) {
    put(root, secret, 'SECRET');
  }
  const deveco = join(base, name, 'deveco');
  put(deveco, 'Contents/tools/hvigor/bin/hvigorw',
    '#!/bin/sh\nmkdir -p entry/build/default/outputs/default\necho hap > entry/build/default/outputs/default/entry-default-unsigned.hap\n');
  chmodSync(join(deveco, 'Contents/tools/hvigor/bin/hvigorw'), 0o755);
  const run = (work, env = {}) => spawnSync('bash', [join(root, 'scripts/build-unsigned-ascii.sh')], {
    cwd: root, encoding: 'utf8', env: { ...process.env, DEVECO_HOME: deveco, TAUTHH_ASCII_BUILD_DIR: work, ...env }
  });
  return { root, run, work: join(base, name, 'work') };
}

test('只复制 git 管理的应用源码，签名资料和本机缓存不进入构建目录；可重复运行', () => {
  const f = fixture('copy');
  for (let i = 0; i < 2; i++) {
    const result = f.run(f.work);
    assert.equal(result.status, 0, result.stdout + result.stderr);
  }
  assert.ok(existsSync(join(f.root, 'dist/TauthH-v0.0.1-1-unsigned.hap')));
  const copied = readdirSync(f.work, { recursive: true }).map(String);
  for (const wanted of ['app/entry/src/tracked.ets', 'app/entry/src/uncommitted file.ets', 'app/entry/build-profile.json5']) {
    assert.ok(copied.includes(wanted), wanted);
  }
  assert.deepEqual(copied.filter((path) => /\.sign|sign-config|\.csr|\.p12|workbuddy|qoder|\.tmp-/.test(path)), []);
  const grep = spawnSync('grep', ['-rl', 'SECRET', f.work], { encoding: 'utf8' });
  assert.equal(grep.stdout, '');
});

test('构建目录指向已有资料、仓库或主目录时拒绝，不删除任何内容', () => {
  const f = fixture('guard');
  const mine = join(base, 'guard', 'mine');
  put(mine, 'photo.txt');
  const home = join(base, 'guard', 'home');
  put(home, 'keep.txt');
  put(f.root, 'relative-dir/keep.txt');
  for (const [work, keep] of [[mine, join(mine, 'photo.txt')], [f.root, join(f.root, 'app/AppScope/app.json5')],
    [dirname(f.root), join(f.root, 'app/AppScope/app.json5')], [join(f.root, 'app'), join(f.root, 'app/AppScope/app.json5')],
    [home, join(home, 'keep.txt')], ['relative-dir', join(f.root, 'relative-dir/keep.txt')]]) {
    // 全部是临时目录：即使检查失效，也不会碰到真实资料。
    const result = f.run(work, { HOME: home });
    assert.notEqual(result.status, 0, work + ' 应被拒绝');
    assert.ok(existsSync(keep), work + ' 下的内容被删除');
    assert.match(result.stderr, /TAUTHH_ASCII_BUILD_DIR/);
  }
});

test('test-all.sh 覆盖 tools 下的全部测试文件，新增测试不会被漏跑', () => {
  const script = readFileSync(new URL('../scripts/test-all.sh', import.meta.url), 'utf8');
  const missing = readdirSync(new URL('.', import.meta.url))
    .filter((name) => name.endsWith('.test.mjs') && !script.includes(`"tools/${name}"`));
  assert.deepEqual(missing, []);
});


test('即使签名占位文件被错误加入 Git，也在复制前拦截；不能写入临时构建目录', () => {
  const f = fixture('tracked-secret');
  execFileSync('git', ['add', '-f', 'app/.sign/sign-config.json5'], {cwd: f.root});
  const result = f.run(f.work);
  assert.notEqual(result.status, 0);
  assert.match(result.stderr, /源码清单包含签名材料/);
  assert.equal(existsSync(join(f.work, 'app/.sign/sign-config.json5')), false);
});
