import { formBindingData, FormExtensionAbility, formInfo } from '@kit.FormKit';
import { Want } from '@kit.AbilityKit';

/**
 * 服务卡片入口：静态卡片，点按通过 FormLink 打开 App 首页。
 * 说明：三方卡片不支持秒级刷新，因此卡片只做"入口"，不展示实时验证码。
 */
export default class AuthyFormAbility extends FormExtensionAbility {
  onAddForm(want: Want) {
    const formData: string = '';
    return formBindingData.createFormBindingData(formData);
  }

  onCastToNormalForm(formId: string) {
  }

  onUpdateForm(formId: string) {
  }

  onChangeFormVisibility(newStatus: Record<string, number>) {
  }

  onFormEvent(formId: string, message: string) {
  }

  onRemoveForm(formId: string) {
  }

  onAcquireFormState(want: Want) {
    return formInfo.FormState.READY;
  }
}
