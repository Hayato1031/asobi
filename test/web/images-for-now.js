// check.js does not know a Reel's "images" yet (photos are drawn on the Canvas
// from the painter's merge on). For the tests of what the pages do with a photo
// until then: this goes after check.js, and lets them past it as they are.
// Once check.js takes "images", this file and its uses go away.
"use strict";
module.exports = `(function (g) {
  var check = g.AsobiCheck;
  function reel(value) {
    if (!value || !value.images) return check.reel(value);
    var rest = Object.assign({}, value);
    delete rest.images;
    return Object.assign(check.reel(rest), { images: value.images.map(function (image) { return Object.assign({}, image); }) });
  }
  g.AsobiCheck = Object.freeze(Object.assign({}, check, { reel: reel }));
})(typeof self !== "undefined" ? self : this);
`;
