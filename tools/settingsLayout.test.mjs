import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
const source = fs.readFileSync(new URL('../app/entry/src/main/ets/pages/Settings.ets', import.meta.url), 'utf8');
test('appearance is first; migration and backup operations share a card', () => {
  const page = source.slice(source.indexOf('  destinationBuilder('));
  const appearance = page.indexOf("this.sectionLabel($r('app.string.appearance_title'))");
  const backup = page.indexOf("this.sectionLabel($r('app.string.settings_migration_backup'))");
  assert.equal(appearance, page.indexOf('this.sectionLabel('));
  assert.ok(appearance >= 0 && backup > appearance);
  const card = page.slice(backup, page.indexOf(".borderRadius(16)", backup));
  for (const entry of ["pages/Import", "this.backupActionRow(false)", "this.backupActionRow(true)", "this.lastBackupRow()"]) {
    assert.ok(card.includes(entry));
  }
});
test('appearance uses neutral labels and existing accent on bare text and arrow', () => {
  const row = source.slice(source.indexOf("  private appearanceRow("), source.indexOf("  appearanceRows()"));
  assert.match(row, /Text\(label\).*sys.color.font_primary/);
  assert.equal((row.match(/app.color.accent/g) ?? []).length, 2);
  assert.match(row, /arrowtriangle_down_fill/);
  assert.match(row, /\.bindMenu/);
  assert.doesNotMatch(row, /Select\(|backgroundColor|borderRadius|\.systemMaterial/);
  assert.match(source, /options.systemMaterial.*ImmersiveStyle.THICK/);
  assert.match(source, /MenuItem.*selected\(selected === item.key\)/);
});
