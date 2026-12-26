/* Reaya frame guard (clickjacking fallback).
   GitHub Pages cannot send X-Frame-Options or a CSP frame-ancestors header, so
   each page refuses to stay inside a frame itself. Loaded early from <head>. */
(function () {
  'use strict';
  try {
    if (window.top === window.self) return;
    try { window.top.location.href = window.self.location.href; } catch (e) { /* cross-origin parent */ }
    var d = document.documentElement;
    if (d) d.style.display = 'none';
  } catch (_) {}
})();
