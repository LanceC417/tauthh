/**
 * 首页系统材质 / 消息反馈适配层。
 *
 * 关键点（官方 API 26 兼容性保护写法）：
 * - uiMaterial 只在 API 26+ 存在，老设备直接调用会崩；
 * - 顶层 import 新模块在低版本运行时是安全的，但链式调用 .systemMaterial() 不安全；
 * - 因此系统材质统一收口到 AttributeModifier，并在 modifier 内做「sdkApiVersion + apiAvailable」双层守卫；
 * - 不支持材质的设备只使用半透明纯色（不用模糊/渐变去仿造系统材质）。
 */
import { deviceInfo } from '@kit.BasicServicesKit';
import { PromptAction, UIContext, uiMaterial } from '@kit.ArkUI';
import { showMaterialToast, showPopupAlert } from './popupMaterial';

const MATERIAL_API_VERSION: number = 26;

/**
 * 给 Row 容器加系统材质；老设备 / 不支持材质的设备退回纯色。
 *
 * 首页标题栏控件用 ULTRA_THIN。允许交互的控件请求系统默认光感，不手绘高光或混色。
 */
export class HomeSurfaceModifier implements AttributeModifier<RowAttribute> {
  private fallback: ResourceColor;
  private ultraThin: boolean;
  private interactive: boolean;

  constructor(fallback: ResourceColor, ultraThin: boolean, interactive: boolean) {
    this.fallback = fallback;
    this.ultraThin = ultraThin;
    this.interactive = interactive;
  }

  applyNormalAttribute(instance: RowAttribute): void {
    if (deviceInfo.sdkApiVersion >= MATERIAL_API_VERSION) {
      // 内层字面量 apiAvailable 用于消除编译期 API 兼容性告警，同时保证只在 26+ 执行。
      if (deviceInfo.apiAvailable('26.0.0')) {
        if (uiMaterial.isImmersiveMaterialSupported()) {
          const materialStyle: uiMaterial.ImmersiveStyle =
            this.ultraThin ? uiMaterial.ImmersiveStyle.ULTRA_THIN : uiMaterial.ImmersiveStyle.THIN;
          try {
            instance.systemMaterial(new uiMaterial.ImmersiveMaterial({
              style: materialStyle,
              interactive: this.interactive,
              lightEffect: this.interactive ? {} : undefined,
              applyShadow: false
            }));
            return;
          } catch (err) {
            // 系统材质异常时退回纯色，绝不能因为装饰效果让首页白屏。
            instance.backgroundColor(this.fallback);
            return;
          }
        }
      }
      // API 26 但设备/系统不支持沉浸材质：用纯色兜底，不伪造模糊。
      instance.backgroundColor(this.fallback);
      return;
    }
    // API 20~24 等老设备：不触碰任何 26 API，只用纯色兜底。
    instance.backgroundColor(this.fallback);
  }
}

/**
 * 统一的提示反馈：API 26+ 使用系统材质 Toast，老设备使用普通 Toast。
 * 不设置 backgroundColor / backgroundBlurStyle，避免与系统材质冲突。
 * 定位与其它页面一致：官方 alignment + offset，只出现在可用屏幕上方三分之一。
 */
export function showHomeToast(feedback: PromptAction, message: string): void {
  showMaterialToast(feedback, message);
}

/** 首页确认框保持原生 UIContext AlertDialog，并复用统一的文字按钮与材质守卫。 */
export function showHomeAlert(context: UIContext, options: AlertDialogParamWithButtons): void {
  showPopupAlert(context, options);
}
