import assert from 'node:assert/strict';
import test from 'node:test';
import { awaitParallelBootStep, createCanUseViewer } from './viewerGuard.js';

test('createCanUseViewer is false after abort flag', () => {
  const viewerRef = { current: { isDestroyed: () => false } };
  const abortedRef = { current: true };
  assert.equal(createCanUseViewer(viewerRef, abortedRef)(), false);
});

test('createCanUseViewer is false when viewer is destroyed', () => {
  const viewerRef = { current: { isDestroyed: () => true } };
  const abortedRef = { current: false };
  assert.equal(createCanUseViewer(viewerRef, abortedRef)(), false);
});

test('awaitParallelBootStep rejects when viewer becomes unusable during imagery load', async () => {
  const viewerRef = { current: { isDestroyed: () => true } };
  const abortedRef = { current: false };
  const canUseViewer = createCanUseViewer(viewerRef, abortedRef);

  await assert.rejects(
    () => awaitParallelBootStep(Promise.resolve(), canUseViewer),
    (error) => error.code === 'EBWIKI_GLOBE_BOOT_ABORTED',
  );
});

test('awaitParallelBootStep allows work when viewer stays usable', async () => {
  const viewerRef = { current: { isDestroyed: () => false } };
  const abortedRef = { current: false };
  const canUseViewer = createCanUseViewer(viewerRef, abortedRef);

  await assert.doesNotReject(() => awaitParallelBootStep(Promise.resolve(), canUseViewer));
});