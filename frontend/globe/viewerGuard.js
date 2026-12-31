// Coordinates parallel globe boot work (cases JSON + imagery) with viewer teardown.
export function createCanUseViewer(viewerRef, abortedRef) {
  return () => {
    const viewer = viewerRef.current;
    return Boolean(viewer && !abortedRef.current && !viewer.isDestroyed());
  };
}

export async function awaitParallelBootStep(promise, canUseViewer) {
  await promise;
  if (!canUseViewer()) {
    const error = new Error('Globe boot aborted');
    error.code = 'EBWIKI_GLOBE_BOOT_ABORTED';
    throw error;
  }
}