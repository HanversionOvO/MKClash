import { Want } from '@kit.AbilityKit';
import { FormExtensionAbility, formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const FILE = '/mk-form.json';
const INSTANCES = '/mk-cards';

export interface StatusSnapshot {
  running: boolean;
  status: string;
  mode: string;
  stamp: string;
}

export async function publishStatus(root: string, snapshot: StatusSnapshot): Promise<void> {
  const data = JSON.stringify(snapshot);
  const file = await fs.open(root + FILE + '.tmp', fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  try {
    await fs.write(file.fd, data);
  } finally {
    await fs.close(file);
  }
  await fs.rename(root + FILE + '.tmp', root + FILE);
  const folder = root + INSTANCES;
  if (!await fs.access(folder)) return;
  const ids = await fs.listFile(folder);
  for (const id of ids) {
    if (!/^[0-9]+$/.test(id)) continue;
    try {
      await formProvider.updateForm(id, formBindingData.createFormBindingData(data));
    } catch {
      hilog.warn(0, 'MKForm', 'Card update unavailable');
    }
  }
}

export default class StatusForm extends FormExtensionAbility {
  private load(): formBindingData.FormBindingData {
    try {
      const value = fs.readTextSync(this.context.filesDir + FILE);
      return formBindingData.createFormBindingData(value);
    } catch {
      return formBindingData.createFormBindingData({});
    }
  }

  onAddForm(want: Want): formBindingData.FormBindingData {
    const id = String(want.parameters?.[formInfo.FormParam.IDENTITY_KEY] ?? '');
    const path = this.context.filesDir + INSTANCES;
    if (/^[0-9]+$/.test(id)) {
      try {
        if (!fs.accessSync(path)) fs.mkdirSync(path);
        fs.closeSync(fs.openSync(path + '/' + id, fs.OpenMode.WRITE_ONLY | fs.OpenMode.CREATE));
      } catch {
        hilog.warn(0, 'MKForm', 'Card registration unavailable');
      }
    }
    return this.load();
  }

  onRemoveForm(id: string): void {
    if (/^[0-9]+$/.test(id)) {
      fs.unlink(this.context.filesDir + INSTANCES + '/' + id).catch(() => {});
    }
  }

  onUpdateForm(formId: string): void {
    formProvider.updateForm(formId, this.load()).catch(() => {
      hilog.warn(0, 'MKForm', 'Card refresh unavailable');
    });
  }
}
