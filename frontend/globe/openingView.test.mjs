import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { OPENING_VIEW_DEGREES, useOpeningView } from './openingView.js';

const inView = (lng, lat) =>
  lng >= OPENING_VIEW_DEGREES.west &&
  lng <= OPENING_VIEW_DEGREES.east &&
  lat >= OPENING_VIEW_DEGREES.south &&
  lat <= OPENING_VIEW_DEGREES.north;

test('opening view covers the contiguous United States', () => {
  assert.ok(inView(-122.33, 47.61), 'Seattle');
  assert.ok(inView(-117.16, 32.72), 'San Diego');
  assert.ok(inView(-80.19, 25.76), 'Miami');
  assert.ok(inView(-70.26, 43.66), 'Portland, Maine');
});

test('opening view becomes the camera default and home view', () => {
  const Cesium = {
    Camera: {},
    Rectangle: { fromDegrees: (...degrees) => degrees },
  };
  useOpeningView(Cesium);
  assert.deepEqual(Cesium.Camera.DEFAULT_VIEW_RECTANGLE, [-125, 24, -66, 50]);
  assert.equal(Cesium.Camera.DEFAULT_VIEW_FACTOR, 0);
});

test('case coordinates do not move the opening camera', () => {
  const mainJs = readFileSync(new URL('./main.js', import.meta.url), 'utf8');
  assert.match(mainJs, /useOpeningView\(Cesium\);[\s\S]*new Cesium\.Viewer\(/);
  assert.doesNotMatch(mainJs, /flyTo|setView|zoomTo/);
});
