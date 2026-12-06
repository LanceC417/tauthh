/**
 * 系统备份扩展（BackupExtensionAbility）。
 *
 * 目前是空实现：账号种子放在 Asset Store，不适合走系统“整包备份”。
 * 用户侧的备份入口在设置页的“加密备份”，这里只保留系统要求的生命周期。
 */
import { hilog } from '@kit.PerformanceAnalysisKit';
import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';

const DOMAIN = 0x0000;

export default class EntryBackupAbility extends BackupExtensionAbility {
  /** 系统触发备份：当前不导出任何数据。 */
  async onBackup() {
    hilog.info(DOMAIN, 'testTag', 'onBackup ok');
    await Promise.resolve();
  }

  /** 系统触发恢复：当前不导入任何数据。 */
  async onRestore(bundleVersion: BundleVersion) {
    hilog.info(DOMAIN, 'testTag', 'onRestore ok %{public}s', JSON.stringify(bundleVersion));
    await Promise.resolve();
  }
}