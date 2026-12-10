import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { Script } from 'node:vm';

// Bundle the independently testable editor with the existing self-contained cabin art.
// No runtime request or dependency is needed by the inline preview.
const file = name => new URL(name, import.meta.url);
const read = name => readFile(file(name), 'utf8');
const [base, model, view] = await Promise.all([
  read('pookie-place-the-lamp.html'), read('den-editor-state.mjs'), read('den-editor-view.mjs')
]);
function replace(source, before, after) {
  assert(source.includes(before), 'Unexpected den template: '+before);
  return source.replace(before, () => after);
}
let html = replace(base, '<option value="accent">Accent section only</option>',
  '<option value="accent">Accent section only</option><option value="bed">Bed frame</option><option value="quilt">Quilt</option>');
html = replace(html, '<button type="button" data-paint="sage" aria-pressed="true">',
  '<button type="button" data-paint="original" aria-pressed="true">Original</button><button type="button" data-paint="sage" aria-pressed="false">');
html = replace(html, 'Drag the lamp, tap the floor, or use the arrow buttons.', 'Drag, tap to place, or nudge your selection.');
html = replace(html, '</div>\n      <div class="actions"><button class="primary" type="button" data-action="share-item"',
  '<label>Finish <select class="finish" aria-label="Furniture finish"></select></label></div>\n      <div class="actions"><button class="primary" type="button" data-action="share-item"');
html = replace(html, '<button class="primary" type="button" data-action="approve">',
  '<button type="button" data-action="review-proposal" hidden>View partner preview</button><button class="primary" type="button" data-action="approve">');
html = replace(html, 'Suggest paint to partner', 'Suggest colors to partner');
html = replace(html, 'Undo move', 'Undo edit');
html = replace(html, 'aria-label="Nudge lamp"', 'aria-label="Nudge selected item"');
html = html.replaceAll('aria-label="Move lamp ', 'aria-label="Move item ');
html = html.replace(/(<div class="catalog"[^>]*>)[\s\S]*?(<\/div>\s*<div class="placement")/, '$1$2');
const js = '(() => {\n'+model.replace(/^export /gm,'')+'\n'+
  view.replace(/^import .*\n/,'').replace(/^export /gm,'')+
  '\nmountDenEditor(document.getElementById("pookie-workshop"));\n})();';
new Script(js);
html = html.replace(/<script>[\s\S]*?<\/script>/, () => '<script>\n'+js+'\n</script>');
assert(Buffer.byteLength(html)<1_000_000);
await writeFile(file('pookie-decorate-together.html'), html);
