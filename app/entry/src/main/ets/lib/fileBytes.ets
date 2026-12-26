/**
 * 整文件读写。系统接口允许一次只处理一部分，这里循环到写满 / 读满为止；
 * 备份文件残缺比失败更糟（用户以为备份成功），所以任何不完整都抛错。
 */
import { t } from './localeText';
import { fileIo as fs } from '@kit.CoreFileKit';

/** 覆盖写入一个文件并核对落盘大小；失败时删掉残缺文件再抛错。 */
export function writeAllBytes(target: string, data: Uint8Array): void {
  let file: fs.File | null = null;
  let complete: boolean = false;
  try {
    file = fs.openSync(target, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    let written: number = 0;
    while (written < data.length) {
      // slice 会复制出独立缓冲区：data 可能只是更大缓冲区的一段视图。
      const count: number = fs.writeSync(file.fd, data.slice(written).buffer as ArrayBuffer);
      if (count <= 0) {
        break;
      }
      written = written + count;
    }
    fs.fsyncSync(file.fd);
    complete = written === data.length && fs.statSync(file.fd).size === data.length;
  } catch (err) {
    throw err as Error;
  } finally {
    if (file !== null) {
      closeQuietly(file);
      if (!complete) {
        removeIncomplete(target);
      }
    }
  }
  if (!complete) {
    throw new Error(t('备份文件写入不完整'));
  }
}

/** 从已打开的文件读取 size 字节；读不满就抛错。 */
export function readAllBytes(fd: number, size: number): Uint8Array {
  const result: Uint8Array = new Uint8Array(size);
  let offset: number = 0;
  while (offset < size) {
    const chunk: ArrayBuffer = new ArrayBuffer(size - offset);
    let count: number = 0;
    try {
      count = fs.readSync(fd, chunk);
    } catch (err) {
      throw err as Error;
    }
    if (count <= 0) {
      throw new Error(t('备份文件读取不完整'));
    }
    result.set(new Uint8Array(chunk, 0, count), offset);
    offset = offset + count;
  }
  return result;
}

function closeQuietly(file: fs.File): void {
  try {
    fs.closeSync(file);
  } catch (err) {
    // 内容已 fsync 并核对过大小，关闭失败不影响结果，也不能盖掉原始写入错误。
  }
}

function removeIncomplete(target: string): void {
  try {
    fs.unlinkSync(target);
  } catch (err) {
    // 部分系统 URI 不支持直接删除：保留原始写入错误，由调用方提示备份失败。
  }
}
