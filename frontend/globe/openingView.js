// Where the globe opens, and where its home button returns: the contiguous United States.
// Fixed on purpose. Framing every case let a few wrong coordinates swing the view to the Pacific.
export const OPENING_VIEW_DEGREES = Object.freeze({
  west: -125,
  south: 24,
  east: -66,
  north: 50,
});

export function useOpeningView(Cesium) {
  const { west, south, east, north } = OPENING_VIEW_DEGREES;
  Cesium.Camera.DEFAULT_VIEW_RECTANGLE = Cesium.Rectangle.fromDegrees(west, south, east, north);
  Cesium.Camera.DEFAULT_VIEW_FACTOR = 0;
}
