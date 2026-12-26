import { t } from '../app/entry/src/main/ets/lib/localeText.ts';
// 备份文件读写：系统接口可能只写/读一部分，必须写满、读满，否则报错，不能把残缺备份当成功。
// 运行：node --test tools/fileBytes.test.mjs
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const lib = (name) => readFileSync(new URL('../app/entry/src/main/ets/lib/' + name + '.ets', import.meta.url), 'utf8');
const code = stripTypeScriptTypes(lib('fileBytes').replace(/^import .*;\n/gm, '').replace(/^export /gm, ''));

function harness({ chunk = Infinity, stall = false, before = [], sizeLie = 0 } = {}) {
  const disk = new Map([['old', Uint8Array.from(before)]]);
  const state = { closed: 0, pos: 0, removed: [] };
  const fs = {
    OpenMode: { READ_ONLY: 0, READ_WRITE: 1, CREATE: 2, TRUNC: 4 },
    openSync(target, mode) {
      if (!disk.has(target)) {
        if (!(mode & 2)) throw new Error('missing');
        disk.set(target, new Uint8Array(0));
      }
      if (mode & 4) disk.set(target, new Uint8Array(0));
      state.pos = 0;
      return { fd: target };
    },
    closeSync() { state.closed++; },
    fsyncSync() {},
    statSync: (fd) => ({ size: disk.get(fd).length + sizeLie }),
    unlinkSync(target) { state.removed.push(target); disk.delete(target); },
    writeSync(fd, buffer, options) {
      if (stall) return 0;
      const bytes = new Uint8Array(buffer).slice(0, Math.min(chunk, options?.length ?? buffer.byteLength));
      const old = disk.get(fd);
      const next = new Uint8Array(Math.max(old.length, state.pos + bytes.length));
      next.set(old);
      next.set(bytes, state.pos);
      disk.set(fd, next);
      state.pos += bytes.length;
      return bytes.length;
    },
    readSync(fd, buffer) {
      const bytes = disk.get(fd).slice(state.pos, state.pos + Math.min(chunk, buffer.byteLength));
      new Uint8Array(buffer).set(bytes);
      state.pos += bytes.length;
      return bytes.length;
    }
  };
  const api = new Function('t', 'fs', code + ';return { writeAllBytes, readAllBytes };')(t, fs);
  return { api, disk, state };
}
const data = Uint8Array.from({ length: 100 }, (_, i) => i);

test('分多次才写完时继续写满；覆盖更长的旧文件不留尾巴；视图数组只写自己的部分', () => {
  const h = harness({ chunk: 33, before: new Array(500).fill(9) });
  h.api.writeAllBytes('old', data);
  assert.deepEqual(h.disk.get('old'), data);
  const backing = Uint8Array.from({ length: 300 }, () => 7);
  backing.set(data, 50);
  h.api.writeAllBytes('new', backing.subarray(50, 150));
  assert.deepEqual(h.disk.get('new'), data);
  assert.equal(h.state.closed, 2);
});

test('写不动或落盘大小不对时报错，并删掉残缺文件', () => {
  for (const options of [{ stall: true }, { sizeLie: -1 }]) {
    const h = harness(options);
    assert.throws(() => h.api.writeAllBytes('new', data), /写入不完整/);
    assert.equal(h.disk.has('new'), false);
    assert.equal(h.state.closed, 1);
  }
});

test('读取同样要读满，读不满时报错', () => {
  const h = harness({ chunk: 7, before: data });
  assert.deepEqual(h.api.readAllBytes('old', data.length), data);
  assert.throws(() => h.api.readAllBytes('old', data.length + 1), /读取不完整/);
});

test('备份的默认目录、另存为、选择恢复文件都走同一套读写', () => {
  assert.match(lib('backupDir'), /writeAllBytes\(targets\[i\], data\)/);
  assert.match(lib('backupFile'), /writeAllBytes\(uri, data\)/);
  assert.match(lib('backupFile'), /readAllBytes\(file\.fd, stat\.size\)/);
  for (const name of ['backupDir', 'backupFile']) assert.doesNotMatch(lib(name), /fs\.(writeSync|readSync)\(/);
});
