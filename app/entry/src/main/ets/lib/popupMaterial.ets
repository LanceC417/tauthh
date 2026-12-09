/**
 * 非首页页面的弹窗 / 提示统一出口（官方 API 26 系统材质 + 老系统回退）。
 *
 * 为什么单独一个文件：
 * - 首页的 showHomeToast / showHomeAlert 及其它页面复用这里的实现；
 * - 添加账号 / 设置 / 编辑账号 / 迁移助手四个页面共用同一套守卫逻辑，避免各页复制材质判断。
 *
 * 关键点（与 homeSurface 同一套官方兼容性保护写法）：
 * - uiMaterial 只在 API 26+ 存在，老设备直接调用会崩；顶层 import 在低版本运行时安全，
 *   但调用材质 API 不安全，所以统一收口到函数内做「sdkApiVersion + apiAvailable + isImmersiveMaterialSupported」三层守卫；
 * - 模块级 promptAction.showToast / showDialog 自 API 18 起废弃，AlertDialog.show 自 API 18 起废弃
 *   （AlertDialog 类自 API 26 起废弃），统一改走 UIContext，避免 UI 上下文歧义；
 * - 老系统 / 不支持材质的设备只去掉材质，其余参数（文案、按钮顺序、回调）原样交给系统；
 * - 短提示和菜单保留 ULTRA_THIN；模态对话框使用系统默认厚度 ULTRA_THICK，保留原生遮罩。
 * - ArkUI 的算力材质档位由设备和系统设定；ImmersiveStyle 表示样式，不是可设置的档位。
 */
import { deviceInfo } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { display, PromptAction, UIContext, promptAction, uiMaterial } from '@kit.ArkUI';

const MATERIAL_API_VERSION: number = 26;
const MATERIAL_LOG_DOMAIN: number = 0x0;
let lastToastMaterialPath: string = '';

// 当前设备是否可用官方沉浸式系统材质；任何异常都按「不可用」处理，绝不影响主流程。
export function isImmersiveMaterialAvailable(): boolean {
  if (deviceInfo.sdkApiVersion < MATERIAL_API_VERSION) {
    return false;
  }
  // 内层字面量 apiAvailable 用于消除编译期 API 兼容性告警，同时保证只在 26+ 执行。
  if (deviceInfo.apiAvailable('26.0.0')) {
    try {
      return uiMaterial.isImmersiveMaterialSupported();
    } catch (err) {
      return false;
    }
  }
  return false;
}

// 标题栏 / 官方返回键背板的沉浸光感材质：薄材质 + 光感交互。
export function titleBarMaterial(): SystemUiMaterial | undefined {
  if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (isImmersiveMaterialAvailable()) {
        return new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
          interactive: true,
          lightEffect: {}
        });
      }
    }
  }
  return undefined;
}

// 模态需要遮挡底层账号和验证码；恢复官方默认 ULTRA_THICK。厚度不是设备算力档位。
export function dialogMaterial(): SystemUiMaterial | undefined {
  if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (isImmersiveMaterialAvailable()) {
        return new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THICK,
          applyShadow: true
        });
      }
    }
  }
  return undefined;
}

// 卡片菜单使用原生超薄材质；不改动菜单的行为与验证码内容。
export function moreMenuOptions(): MenuOptions {
  if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
    if (deviceInfo.apiAvailable('26.0.0') && isImmersiveMaterialAvailable()) {
      try {
        return {
          systemMaterial: new uiMaterial.ImmersiveMaterial({
            style: uiMaterial.ImmersiveStyle.ULTRA_THIN
          })
        };
      } catch (err) {
        // 材质不可用时保留原生菜单。
      }
    }
  }
  return {};
}

// Toast 使用 ULTRA_THIN 的原生折射层，不叠色、不额外模拟触摸反馈。
function toastMaterial(): SystemUiMaterial | undefined {
  if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (isImmersiveMaterialAvailable()) {
        return new uiMaterial.ImmersiveMaterial({
          style: uiMaterial.ImmersiveStyle.ULTRA_THIN,
          applyShadow: true
        });
      }
    }
  }
  return undefined;
}

/**
 * Toast 官方定位（ShowToastOptions.alignment + offset）用的纵向偏移，单位 px。
 *
 * 官方约束：offset 只接受 px；设置 alignment 后 bottom 不再生效。
 * 目标：从当前应用窗口的上安全区之下起算，Toast 位于可用区高度约三分之一处。
 * 窗口未就绪才回退到屏幕高度，避免在分屏、旋转或桌面小窗里按整块屏幕误算。
 */
export function toastOffsetPx(): number {
  try {
    const d: display.Display = display.getDefaultDisplaySync();
    const density: number = d.densityPixels > 0 ? d.densityPixels : 1;
    const topVp: number = AppStorage.get<number>('safeTop') ?? 0;
    const bottomVp: number = AppStorage.get<number>('safeBottom') ?? 0;
    const measuredHeightPx: number = AppStorage.get<number>('appWindowHeightPx') ?? 0;
    const heightPx: number = measuredHeightPx > 0 ? measuredHeightPx : d.height;
    const usablePx: number = heightPx - (topVp + bottomVp) * density;
    // Alignment.Top 已以顶部安全区为基准；再加 safeTop 会重复留白。
    // 原生 Toast 从其上沿对齐，用约半个单行 Toast 的高度把视觉中心放在目标位置。
    const halfToastVp: number = 18;
    return Math.max(0, Math.round(usablePx / 3 - halfToastVp * density));
  } catch (err) {
    return 0;
  }
}

/**
 * Toast：文案原样透传；统一放在可用窗口约三分之一处，避免被底部手势条或键盘挡住。
 */
export function showPopupToast(context: UIContext, message: string): void {
  showMaterialToast(context.getPromptAction(), message);
}

// 同一套路径同时服务首页与设置页；诊断只记录材质路径，不记录通知正文，也不会重复刷日志。
function logToastMaterialPath(path: string): void {
  if (path !== lastToastMaterialPath) {
    lastToastMaterialPath = path;
    hilog.info(MATERIAL_LOG_DOMAIN, 'TauthHMaterial', 'toast path: %{public}s', path);
  }
}

export function showMaterialToast(feedback: PromptAction, message: string): void {
  const options: promptAction.ShowToastOptions = {
    message: message,
    duration: 2000,
    alignment: Alignment.Top,
    offset: { dx: 0, dy: toastOffsetPx() }
  };
  try {
    if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
      if (deviceInfo.apiAvailable('26.0.0')) {
        const material: SystemUiMaterial | undefined = toastMaterial();
        if (material !== undefined) {
          options.systemMaterial = material;
          feedback.showToast(options);
          logToastMaterialPath('immersive-ultra-thin-requested');
          return;
        }
      }
    }
  } catch (err) {
    // 若材质请求失败，仍用相同位置和文案回退到系统 Toast。
    logToastMaterialPath('immersive-request-failed');
    options.systemMaterial = undefined;
  }
  try {
    feedback.showToast(options);
    logToastMaterialPath('native-default-requested');
  } catch (err) {
    // 不让提示失败影响复制、删除或备份结果。
  }
}

/**
 * 确认框（AlertDialog）：居中、标题 + 正文 + 两个文字动作，按钮顺序与回调原样透传。
 * 破坏性动作由调用方用 app.color.danger 标红，保持平台样式。
 */
export function showPopupAlert(context: UIContext, options: AlertDialogParamWithButtons): void {
  // 原生同排文字动作；保留调用方的危险色、禁用状态和回调。
  if (options.primaryButton !== undefined) {
    options.primaryButton.style = DialogButtonStyle.DEFAULT;
    options.primaryButton.backgroundColor = Color.Transparent;
  }
  if (options.secondaryButton !== undefined) {
    options.secondaryButton.style = DialogButtonStyle.DEFAULT;
    options.secondaryButton.backgroundColor = Color.Transparent;
  }
  const material: SystemUiMaterial | undefined = dialogMaterial();
  if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (material !== undefined) {
        options.systemMaterial = material;
      }
    }
  }
  try {
    context.showAlertDialog(options);
  } catch (err) {
    // 确认框不能因为装饰效果卡住流程；去掉材质再试一次，仍失败则放弃。
    options.systemMaterial = undefined;
    try {
      context.showAlertDialog(options);
    } catch (fallbackErr) {
      // ignore
    }
  }
}

/**
 * 系统对话框（showDialog）：返回 Promise，调用方保留原有 .catch 行为。
 * 不在内部重试：用户取消对话框同样会让 Promise reject，重试会把已取消的弹窗再弹一次。
 */
export function showPopupDialog(context: UIContext,
  options: promptAction.ShowDialogOptions): Promise<promptAction.ShowDialogSuccessResponse> {
  const material: SystemUiMaterial | undefined = dialogMaterial();
  if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (material !== undefined) {
        options.systemMaterial = material;
      }
    }
  }
  try {
    return context.getPromptAction().showDialog(options);
  } catch (err) {
    // 同步抛错也交给调用方的 .catch 处理，保持原有失败语义。
    return Promise.reject(err);
  }
}
