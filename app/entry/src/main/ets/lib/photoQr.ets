/**
 * 仅识别系统相册选择器返回的那一张图。URI 与扫码结果仅在本次调用内使用；
 * 不申请全盘相册权限，不复制图片、不记日志、不访问网络。
 */
import { t } from './localeText';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';

export async function pickPhotoQr(googleOnly: boolean): Promise<string | null> {
  if (!canIUse('SystemCapability.FileManagement.PhotoAccessHelper.Core') ||
    !canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
    throw new Error(t('此设备不支持从相册识别，请用相机扫描二维码'));
  }
  const options: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
  options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
  options.maxSelectNumber = 1;
  let uris: string[];
  try {
    const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
    const selection: photoAccessHelper.PhotoSelectResult = await picker.select(options);
    uris = selection.photoUris;
  } catch (_) {
    // 系统相册选择器在用户取消时可能以异常返回。取消属于正常操作：
    // 统一当作“没选图片”返回 null，页面不得据此显示错误或写入任何状态。
    return null;
  }
  if (!uris || uris.length === 0) {
    return null;
  }
  const input: detectBarcode.InputImage = { uri: uris[0] };
  const scanOptions: scanBarcode.ScanOptions = {
    scanTypes: [scanCore.ScanType.QR_CODE],
    enableMultiMode: true
  };
  let results: Array<scanBarcode.ScanResult>;
  try {
    results = await detectBarcode.decode(input, scanOptions);
  } catch (_) {
    throw new Error(t('无法识别这张图片，请选择清晰的二维码图片'));
  }
  let selected: string = '';
  for (let i = 0; i < results.length; i++) {
    const value: string = results[i].originalValue.trim();
    if (!value.startsWith('otpauth-migration://') && (googleOnly || !value.startsWith('otpauth://'))) {
      continue;
    }
    if (selected.length > 0 && selected !== value) {
      throw new Error(t('图片中有多个可导入的二维码，请选择只含一张二维码的图片'));
    }
    selected = value;
  }
  if (selected.length === 0) {
    throw new Error(googleOnly ? t('未找到 Google Authenticator 迁移二维码') : t('未找到账号绑定或迁移二维码'));
  }
  return selected;
}
