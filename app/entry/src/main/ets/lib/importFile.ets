/**
 * 迁移导入文件读取：通过系统文件选择器选备份/导出文件（不需要存储权限）。
 *
 * 只做两件事：
 * 1. 让用户选一个文件（2FAS / Aegis / Bitwarden / Ente 明文导出都用这一个入口，由解析层自动识别格式）；
 * 2. 读成 UTF-8 文本，并在这里先卡一次文件大小，避免误选大文件把主线程撑爆。
 */
import { t } from './localeText';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { IMPORT_MAX_FILE_CHARS } from './totp';

/** 选中的导入文件：name 只用于展示来源，text 交给 lib/totp.ts 的格式识别。 */
export interface PickedImportFile {
  name: string;
  text: string;
}

// 解析层按字符数限制（IMPORT_MAX_FILE_CHARS）；这里再按字节兜一次，避免超大文件先占满内存。
const MAX_IMPORT_FILE_BYTES: number = 16 * 1024 * 1024;

function fileNameFromUri(uri: string): string {
  const lastSlash: number = uri.lastIndexOf('/');
  const raw: string = lastSlash >= 0 ? uri.substring(lastSlash + 1) : uri;
  try {
    return decodeURIComponent(raw);
  } catch (err) {
    return raw;
  }
}

/** 选择并读取一个迁移文件；用户取消返回 null。 */
export async function pickImportFile(context: common.UIAbilityContext): Promise<PickedImportFile | null> {
  if (canIUse('SystemCapability.FileManagement.UserFileService')) {
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['.2fas', '.json', '.txt', '.csv'];
      let uris: Array<string>;
      try {
        uris = await documentPicker.select(options);
      } catch (err) {
        // 系统没有区分“取消”和“选择器故障”的错误码：只记错误码，便于真机排查。
        hilog.warn(0x0000, 'tauthh', 'import picker ended with code %{public}d', (err as BusinessError).code ?? -1);
        // 用户取消时部分系统版本会以异常返回。取消不是错误：返回 null，
        // 调用方必须静默复位 busy，不显示错误、不写状态。
        return null;
      }
      if (uris.length === 0) {
        return null;
      }
      const uri: string = uris[0];
      const file: fs.File = fs.openSync(uri, fs.OpenMode.READ_ONLY);
      try {
        const stat: fs.Stat = fs.statSync(file.fd);
        if (stat.size > MAX_IMPORT_FILE_BYTES) {
          throw new Error(t('文件过大（超过 16MB），可能不是验证器导出文件'));
        }
        if (stat.size < 8) {
          throw new Error(t('文件内容为空或已损坏'));
        }
        const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
        const readLength: number = fs.readSync(file.fd, buffer);
        if (readLength !== stat.size) {
          throw new Error(t('文件读取不完整，请重试'));
        }
        const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
        const text: string = decoder.decodeToString(new Uint8Array(buffer));
        if (text.length > IMPORT_MAX_FILE_CHARS) {
          throw new Error(t('文件过大（超过 ') + String(IMPORT_MAX_FILE_CHARS) + t(' 字符）'));
        }
        const picked: PickedImportFile = {
          name: fileNameFromUri(uri),
          text: text
        };
        return picked;
      } finally {
        fs.closeSync(file);
      }
    } catch (err) {
      // Surface native picker / file I/O failures to the import screen; do not swallow them.
      throw err as Error;
    }
  }
  throw new Error(t('设备不支持选择文件'));
}
