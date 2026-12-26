/**
 * 默认备份目录：Download/TauthH。
 *
 * 只在「导出备份」时创建，应用启动/首页加载不会碰用户文件。
 * 通过 DocumentViewPicker 的 DOWNLOAD 模式零点击拿到 Download 下的目录授权，
 * 再在返回位置创建 TauthH 子目录；拿不到 Download 根权限时退回系统给应用创建的目录。
 *
 * 解析顺序：
 *   1. preferences 里存过的目录 URI（能 listFile 就复用）；
 *   2. DOWNLOAD 模式 picker：优先 Download/TauthH，其次系统给应用的 Download 目录；
 *   3. 写入时先试 URI，失败再试沙箱路径（不同 ROM 支持程度不同）。
 */
import { t } from './localeText';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker, fileUri } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { writeAllBytes } from './fileBytes';
import { AppLockGate } from './appLockGate';
import { getBackupDirUri, setBackupDirUri } from './settings';

const TAG: string = 'tauthh';
const DIR_NAME: string = 'TauthH';
const PLACEHOLDER_NAME: string = '.tauthh-placeholder';
const BUNDLE_DIR_NAME: string = 'com.yopu.tauthh';

export interface BackupFileResult {
  dirUri: string;
  fileUri: string;
  fileName: string;
  displayPath: string;
}

/** 取 URI 最后一段并解码；用于判断是否 Download / 包名目录。 */
function baseName(uri: string): string {
  const raw: string = uri.substring(uri.lastIndexOf('/') + 1);
  try {
    return decodeURIComponent(raw);
  } catch (err) {
    return raw;
  }
}

/** 取父 URI（去掉最后一段）。 */
function parentOf(uri: string): string {
  const idx: number = uri.lastIndexOf('/');
  return idx > 0 ? uri.substring(0, idx) : uri;
}

/** 用户文件 URI → 沙箱路径；部分文件接口只接受后者。 */
export function toSandboxPath(uri: string): string {
  try {
    return new fileUri.FileUri(uri).path;
  } catch (err) {
    return uri;
  }
}

/** 判断 URI 是否是目录；URI 形式不支持时回退到沙箱路径。 */
async function isDirectory(uri: string): Promise<boolean> {
  try {
    const st: fs.Stat = await fs.stat(uri);
    return st.isDirectory();
  } catch (err) {
    const path: string = toSandboxPath(uri);
    if (path === uri) {
      return false;
    }
    try {
      const st: fs.Stat = await fs.stat(path);
      return st.isDirectory();
    } catch (retryErr) {
      return false;
    }
  }
}

/** 列目录；既能验证目录可用，也用于判断持久化 URI 是否失效。 */
async function listNames(dirUri: string): Promise<string[]> {
  try {
    return await fs.listFile(dirUri, { recursion: false });
  } catch (err) {
    const path: string = toSandboxPath(dirUri);
    if (path === dirUri) {
      throw err as Error;
    }
    try {
      return await fs.listFile(path, { recursion: false });
    } catch (retryErr) {
      throw retryErr as Error;
    }
  }
}

/** 确保目录存在：先 mkdir URI，再 mkdir 沙箱路径，最后用 listFile 验证真的可读。 */
async function ensureDir(dirUri: string): Promise<void> {
  try {
    await fs.mkdir(dirUri);
  } catch (err) {
    // 已存在或 URI 形式不支持，继续用沙箱路径尝试
    const path: string = toSandboxPath(dirUri);
    if (path !== dirUri) {
      try {
        await fs.mkdir(path);
      } catch (retryErr) {
        // 已存在时 mkdir 会抛错，由后面的 listFile 判定是否真的可用
      }
    }
  }
  // 必须真的能列目录才算创建成功
  await listNames(dirUri);
}

/** DOWNLOAD 模式若返回占位文件，用完后清掉，不在用户 Download 留痕迹。 */
async function removePlaceholder(uri: string): Promise<void> {
  try {
    await fs.unlink(uri);
    return;
  } catch (err) {
    // 继续尝试沙箱路径
  }
  try {
    await fs.unlink(toSandboxPath(uri));
  } catch (err) {
    // 占位文件已不存在时忽略
  }
}

function pad2(value: number): string {
  return value < 10 ? '0' + String(value) : String(value);
}

function fileStamp(now: Date): string {
  return String(now.getFullYear()) + pad2(now.getMonth() + 1) + pad2(now.getDate())
    + '-' + pad2(now.getHours()) + pad2(now.getMinutes()) + pad2(now.getSeconds());
}

/** 把目录 URI 转成用户可读的「下载/TauthH」；不暴露完整沙箱路径。 */
export function backupDirLabel(dirUri: string): string {
  if (dirUri.length === 0) {
    return t('下载/') + DIR_NAME;
  }
  const path: string = toSandboxPath(dirUri);
  const marker: string = '/Download/';
  let relative: string = '';
  const idx: number = path.indexOf(marker);
  if (idx >= 0) {
    relative = path.substring(idx + marker.length);
  } else {
    relative = baseName(dirUri);
  }
  if (relative === BUNDLE_DIR_NAME) {
    relative = DIR_NAME;
  }
  return relative.length > 0 ? t('下载/') + relative : t('下载/') + DIR_NAME;
}

/**
 * 解析默认备份目录。只应在导出备份时调用：
 * 第一次会创建 Download/TauthH（或系统给应用分配的 Download 目录），之后复用。
 */
export async function ensureBackupDir(context: common.UIAbilityContext): Promise<string> {
  // 新包名不继承旧版目录授权；仅复用当前应用自己已经选过的目录。
  const stored: string = await getBackupDirUri(context).catch((): string => '');
  if (stored.length > 0) {
    try {
      await listNames(stored);
      return stored;
    } catch (err) {
      hilog.warn(0x0000, TAG, 'stored backup dir unavailable, recreate');
    }
  }

  let saved: string;
  if (canIUse('SystemCapability.FileManagement.UserFileService')) {
    const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
    options.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
    options.newFileNames = [PLACEHOLDER_NAME];
    const token: number = AppLockGate.get().beginSystemFlow(t('获取默认备份目录'));
    let uris: Array<string>;
    try {
      uris = await documentPicker.save(options);
    } finally {
      AppLockGate.get().endSystemFlow(token);
    }
    if (uris.length === 0) {
      throw new Error(t('未获得默认备份目录授权'));
    }
    saved = uris[0];
  } else {
    throw new Error(t('设备不支持默认备份目录选择'));
  }
  const saveIsDir: boolean = await isDirectory(saved);
  const savedParent: string = parentOf(saved);
  const savedIsDownload: boolean = baseName(saved) === 'Download';
  const parentIsDownload: boolean = baseName(savedParent) === 'Download';

  const candidates: string[] = [];
  if (!saveIsDir && parentIsDownload) {
    candidates.push(savedParent + '/' + DIR_NAME);
  }
  if (saveIsDir && savedIsDownload) {
    candidates.push(saved + '/' + DIR_NAME);
  }
  if (saveIsDir) {
    if (!savedIsDownload) {
      candidates.push(saved);
    }
  } else {
    candidates.push(savedParent);
  }
  if (parentIsDownload) {
    candidates.push(savedParent + '/' + BUNDLE_DIR_NAME);
  }

  const unique: string[] = [];
  for (let i = 0; i < candidates.length; i++) {
    const candidate: string = candidates[i];
    if (candidate.length > 0 && unique.indexOf(candidate) < 0) {
      unique.push(candidate);
    }
  }

  let resolved: string = '';
  for (let i = 0; i < unique.length; i++) {
    try {
      await ensureDir(unique[i]);
      resolved = unique[i];
      break;
    } catch (err) {
      hilog.error(0x0000, TAG, 'backup dir candidate failed: %{public}s', (err as Error).message);
    }
  }
  if (!saveIsDir) {
    await removePlaceholder(saved);
  }
  if (resolved.length === 0) {
    throw new Error(t('无法创建或访问默认备份目录'));
  }
  hilog.info(0x0000, TAG, 'backup dir resolved: %{public}s', backupDirLabel(resolved));
  await setBackupDirUri(context, resolved);
  return resolved;
}

/**
 * 把加密后的备份直接写入默认目录，不再弹出文件选择器。
 * 用户要求：导出备份时自动选择默认目录，且目录只在此时创建。
 */
export async function saveBackupToDefaultDir(context: common.UIAbilityContext,
  data: Uint8Array, isCurrent: () => boolean = (): boolean => true): Promise<BackupFileResult> {
  const dirUri: string = await ensureBackupDir(context);
  if (!isCurrent()) throw new Error(t('备份会话已取消'));
  const now: Date = new Date();
  const fileName: string = 'TauthH-backup-' + fileStamp(now) + '-' + String(now.getMilliseconds()).padStart(3, '0') + '.ahbk';
  const uriTarget: string = dirUri + '/' + encodeURIComponent(fileName);
  const pathTarget: string = toSandboxPath(dirUri) + '/' + fileName;
  const targets: string[] = [uriTarget];
  if (pathTarget !== uriTarget) {
    targets.push(pathTarget);
  }
  let lastError: Error | null = null;
  for (let i = 0; i < targets.length; i++) {
    if (!isCurrent()) throw new Error(t('备份会话已取消'));
    try {
      writeAllBytes(targets[i], data);
      hilog.info(0x0000, TAG, 'backup written: %{public}s', fileName);
      return {
        dirUri: dirUri,
        fileUri: targets[i],
        fileName: fileName,
        displayPath: backupDirLabel(dirUri) + '/' + fileName
      };
    } catch (err) {
      lastError = err as Error;
      hilog.error(0x0000, TAG, 'backup write failed: %{public}s', (err as Error).message);
    }
  }
  throw new Error(lastError !== null ? lastError.message : t('写入默认备份目录失败'));
}
