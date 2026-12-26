/** 仅写本机剪贴板；通过变化计数与来源验证，尽力清除仍为本次复制的条目，不读取正文。 */
import { pasteboard } from '@kit.BasicServicesKit';

const CLEAR_DELAY_MS: number = 60000;
let timer: number = -1;

export function copySensitiveText(text: string): void {
  const board: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
  const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
  const property: pasteboard.PasteDataProperty = data.getProperty();
  property.shareOption = pasteboard.ShareOption.LOCALDEVICE;
  data.setProperty(property);
  let before: number = -1;
  try {
    before = board.getChangeCount();
  } catch (_) {}
  try {
    board.setDataSync(data);
  } catch (err) {
    throw err as Error;
  }
  if (timer >= 0) clearTimeout(timer);
  timer = -1;
  try {
    const copied: number = board.getChangeCount();
    // 无法确认本次写入的唯一变化计数时不清理，宁可保留也不误删其它应用的内容。
    if (before < 0 || copied <= 0 || copied !== before + 1) return;
    const source: string = board.getDataSource();
    if (source !== 'TauthH' && source !== 'com.yopu.tauthh') return;
    timer = setTimeout((): void => {
      timer = -1;
      try {
        if (board.getChangeCount() === copied && board.getDataSource() === source &&
          board.getChangeCount() === copied) {
          board.clearDataSync();
        }
      } catch (_) {
        // 系统可能拒绝后台清理；不读剪贴板内容，也不申请读权限。
      }
    }, CLEAR_DELAY_MS);
  } catch (_) {}
}
