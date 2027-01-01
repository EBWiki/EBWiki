# EBWiki globe bundle

Builds the Cesium globe served from `/public/globe`.

```bash
cd frontend/globe
npm install
npm run build
```

The globe opens over the contiguous United States, and the home button returns there.
The view is set in `openingView.js` and does not depend on case coordinates, so one wrong
location cannot move it. Run the unit tests with `npm test`.

The globe is drawn pale: Esri's Light Gray Canvas basemap on a near-white background, with no sky or
atmosphere. When that service does not load, the Natural Earth picture that ships with Cesium is
shown instead, washed out.

Map imagery patterns are adapted from [God's Eye View](https://github.com/bilawalsidhu/gods-eye-view) (MIT).
