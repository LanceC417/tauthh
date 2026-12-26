/**
 * 备份文件读写：通过系统文件选择器保存/选择 .ahbk 文件（不需要存储权限）。
 */
import { t } from './localeText';
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { readAllBytes, writeAllBytes } from './fileBytes';

// 系统没有区分“取消”和“选择器故障”的错误码，界面统一按取消处理；只记错误码，便于真机排查。
function logPickerEnd(err: BusinessError): void {
  hilog.warn(0x0000, 'tauthh', 'backup picker ended with code %{public}d', err.code ?? -1);
}

/** 回退方案：弹系统“另存为”，把加密字节写成 .ahbk；默认目录不可用时使用。 */
export async function saveBackupFile(context: common.UIAbilityContext, data: Uint8Array,
  isCurrent: () => boolean = (): boolean => true): Promise<string> {
  if (canIUse('SystemCapability.FileManagement.UserFileService')) {
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      const suffix: string = String(Date.now());
      options.newFileNames = ['TauthH-backup-' + suffix + '.ahbk'];
      let uris: Array<string>;
      try {
        uris = await documentPicker.save(options);
      } catch (err) {
        logPickerEnd(err as BusinessError);
        // 用户取消另存为时可能以异常返回：统一抛“已取消保存”，
        // 页面按取消处理（提示“已取消备份”），不得提示失败。
        throw new Error(t('已取消保存')) as Error;
      }
      if (uris.length === 0) {
        throw new Error(t('已取消保存')) as Error;
      }
      const uri: string = uris[0];
      if (!isCurrent()) throw new Error(t('备份会话已取消'));
      writeAllBytes(uri, data);
      return uri;
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error(t('设备不支持保存备份文件'));
}

/** 选择 .ahbk 备份文件：限制 5MB/64B，避免误选大文件或空文件。 */
export async function pickBackupFile(context: common.UIAbilityContext): Promise<Uint8Array> {
  if (canIUse('SystemCapability.FileManagement.UserFileService')) {
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['.ahbk'];
      let uris: Array<string>;
      try {
        uris = await documentPicker.select(options);
      } catch (err) {
        logPickerEnd(err as BusinessError);
        // 用户取消时部分系统版本会以异常返回：按“未选择备份文件”处理，页面静默取消。
        throw new Error(t('未选择备份文件')) as Error;
      }
      if (uris.length === 0) {
        throw new Error(t('未选择备份文件')) as Error;
      }
      const file: fs.File = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
      try {
        const stat: fs.Stat = fs.statSync(file.fd);
        if (stat.size > 5 * 1024 * 1024) {
          throw new Error(t('备份文件过大（>5MB），可能不是 TauthH 备份'));
        }
        if (stat.size < 64) {
          throw new Error(t('备份文件过小，可能已损坏'));
        }
        return readAllBytes(file.fd, stat.size);
      } finally {
        fs.closeSync(file);
      }
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error(t('设备不支持选择备份文件'));
}
