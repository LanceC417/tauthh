// 测试辅助：从 ArkUI 页面源码里取出真实方法，注入假依赖后在 Node 里执行。
// 只用于不碰 UI 构建器的流程方法；取不到方法时直接失败，避免页面改名后测试悄悄失效。
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { stripTypeScriptTypes } from 'node:module';
import { t } from '../app/entry/src/main/ets/lib/localeText.ts';

const PAGES = new URL('../app/entry/src/main/ets/pages/', import.meta.url);

export function readPage(name) {
  return readFileSync(new URL(name + '.ets', PAGES), 'utf8');
}

/** 取出页面方法组成一个类并实例化；dependencies 是页面里 import 的函数/常量，fields 是初始状态。 */
export function createPage(pageName, methodNames, dependencies, fields) {
  const source = readPage(pageName);
  const methods = methodNames.map((name) => {
    const match = source.match(new RegExp('^  ((?:private )?(?:async )?' + name + '\\([\\s\\S]+?^  \\})$', 'm'));
    assert.ok(match, 'Missing ' + pageName + '.' + name);
    return match[1];
  });
  const program = stripTypeScriptTypes('class Page {\n' + methods.join('\n') + '\n}\n');
  dependencies = { t, ...dependencies };
  const keys = Object.keys(dependencies);
  const Page = new Function(...keys, program + '; return Page;')(...keys.map((key) => dependencies[key]));
  return Object.assign(new Page(), {
    getUIContext: () => ({ getHostContext: () => ({}) }),
    beginSystemFlow: () => 1,
    endSystemFlow: () => {}
  }, fields);
}
