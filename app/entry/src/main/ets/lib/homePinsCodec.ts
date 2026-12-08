/**
 * 首页置顶偏好的纯编解码逻辑（不依赖 HarmonyOS API，可由 Node 测试）。
 *
 * 存储格式：换行分隔的账号 id（id 由十六进制组成，不含换行）。
 */

const SEPARATOR: string = '\n';

/** 去重、去空白，保持输入顺序。 */
export function sanitizePinnedIds(ids: string[]): string[] {
  const seen: Set<string> = new Set<string>();
  const result: string[] = [];
  for (let i = 0; i < ids.length; i++) {
    const id: string = ids[i].trim();
    if (id.length === 0 || seen.has(id)) {
      continue;
    }
    seen.add(id);
    result.push(id);
  }
  return result;
}

/** 序列化置顶 id；空数组保存为空字符串。 */
export function encodePinnedIds(ids: string[]): string {
  return sanitizePinnedIds(ids).join(SEPARATOR);
}

/** 反序列化置顶 id，忽略空行与重复项。 */
export function decodePinnedIds(value: string): string[] {
  if (value.length === 0) {
    return [];
  }
  return sanitizePinnedIds(value.split(SEPARATOR));
}

/** 置顶 / 取消置顶；返回新数组，便于 @State 触发刷新。 */
export function togglePinnedId(ids: string[], id: string): string[] {
  const index: number = ids.indexOf(id);
  const next: string[] = [];
  if (index >= 0) {
    for (let i = 0; i < ids.length; i++) {
      if (i !== index) {
        next.push(ids[i]);
      }
    }
  } else {
    for (let i = 0; i < ids.length; i++) {
      next.push(ids[i]);
    }
    next.push(id);
  }
  return next;
}

/** 删除账号后同步移除置顶记录。 */
export function removePinnedIds(ids: string[], removed: string[]): string[] {
  const removedSet: Set<string> = new Set<string>();
  for (let i = 0; i < removed.length; i++) {
    removedSet.add(removed[i]);
  }
  const next: string[] = [];
  for (let i = 0; i < ids.length; i++) {
    if (!removedSet.has(ids[i])) {
      next.push(ids[i]);
    }
  }
  return next;
}
