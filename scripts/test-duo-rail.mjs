// The native shell (DuoRail.attributeScript) sets data-duo-rail="1" when a web tab on iPhone Duo closed starts
// below the rail bar; the page must then drop its own top inset, and change nothing without the attribute.
import { strict as assert } from 'node:assert';
import { readFileSync } from 'node:fs';

const css = readFileSync(new URL('../src/duo.css', import.meta.url), 'utf8');
const rail = css.indexOf(':root[data-duo-rail="1"] { --duo-safe-top: 0px; }');
const duo = css.indexOf('html[data-device="duo"] {');
assert.ok(rail > 0, 'the data-duo-rail rule is missing');
assert.ok(duo >= 0 && rail > duo, 'the rail rule must follow the Duo root rule');
assert.equal(css.match(/data-duo-rail/g)?.length, 2, 'the attribute is used for nothing else');
console.log('duo-rail: ok');
