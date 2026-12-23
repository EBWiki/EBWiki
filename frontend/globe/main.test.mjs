import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';

test('case popover links escape the InfoBox iframe', () => {
  const mainJs = readFileSync(new URL('./main.js', import.meta.url), 'utf8');
  assert.match(mainJs, /target="_top" rel="noopener noreferrer"/);
  assert.match(mainJs, /caseOpenLink/);
});