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

Map imagery patterns are adapted from [God's Eye View](https://github.com/bilawalsidhu/gods-eye-view) (MIT).
