/**
 * 备份文件读写：通过系统文件选择器保存/选择 .ahbk 文件（不需要存储权限）。
 */
import { common } from '@kit.AbilityKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';

/** 回退方案：弹系统“另存为”，把加密字节写成 .ahbk；默认目录不可用时使用。 */
export async function saveBackupFile(context: common.UIAbilityContext, data: Uint8Array): Promise<string> {
  if (canIUse('SystemCapability.FileManagement.UserFileService')) {
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      const suffix: string = String(Date.now());
      options.newFileNames = ['AuthyH-backup-' + suffix + '.ahbk'];
      const uris: Array<string> = await documentPicker.save(options);
      if (uris.length === 0) {
        throw new Error('已取消保存');
      }
      const uri: string = uris[0];
      const file: fs.File = fs.openSync(uri, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
      try {
        fs.writeSync(file.fd, data.buffer as ArrayBuffer);
      } finally {
        fs.closeSync(file);
      }
      return uri;
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error('设备不支持保存备份文件');
}

/** 选择 .ahbk 备份文件：限制 5MB/64B，避免误选大文件或空文件。 */
export async function pickBackupFile(context: common.UIAbilityContext): Promise<Uint8Array> {
  if (canIUse('SystemCapability.FileManagement.UserFileService')) {
    try {
      const documentPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
      options.maxSelectNumber = 1;
      options.fileSuffixFilters = ['.ahbk'];
      const uris: Array<string> = await documentPicker.select(options);
      if (uris.length === 0) {
        throw new Error('未选择备份文件');
      }
      const file: fs.File = fs.openSync(uris[0], fs.OpenMode.READ_ONLY);
      try {
        const stat: fs.Stat = fs.statSync(file.fd);
        if (stat.size > 5 * 1024 * 1024) {
          throw new Error('备份文件过大（>5MB），可能不是 AuthyH 备份');
        }
        if (stat.size < 64) {
          throw new Error('备份文件过小，可能已损坏');
        }
        const buffer: ArrayBuffer = new ArrayBuffer(stat.size);
        fs.readSync(file.fd, buffer);
        return new Uint8Array(buffer);
      } finally {
        fs.closeSync(file);
      }
    } catch (err) {
      throw err as Error;
    }
  }
  throw new Error('设备不支持选择备份文件');
}
