import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import test from 'node:test';

// Cesium's credit area (its logo and the cesium.com link) must stay visible.
// The globe adds the Esri and OpenStreetMap credits next to it; it must never
// remove or hide what Cesium puts there.
const globeSources = readdirSync(new URL('.', import.meta.url))
  .filter((name) => name.endsWith('.js') && name !== 'vite.config.js')
  .map((name) => ({ name, text: readFileSync(new URL(name, import.meta.url), 'utf8') }));

test('globe code does not reach into the credit container to remove credits', () => {
  for (const { name, text } of globeSources) {
    assert.doesNotMatch(text, /creditContainer/, `${name} touches viewer.cesiumWidget.creditContainer`);
    assert.doesNotMatch(text, /cesium-credit-logoContainer/, `${name} targets the Cesium logo`);
  }
});

test('mapStack still adds the Esri and OpenStreetMap credits', () => {
  const mapStack = globeSources.find(({ name }) => name === 'mapStack.js').text;
  assert.match(mapStack, /addStaticCredit\(\s*new Cesium\.Credit\(ESRI_ATTRIBUTION_HTML, true\)/);
  assert.match(mapStack, /addStaticCredit\(\s*new Cesium\.Credit\('© OpenStreetMap contributors', true\)/);
});
