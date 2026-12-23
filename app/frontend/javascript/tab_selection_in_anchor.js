// Informed by https://github.com/twbs/bootstrap/issues/25220
//
// We will store current tab selection in "anchor" as #tab=[tabID],
// the query param format in anchor is compatible with storing additional things
// there too, like timecodes. Then we tag on page load if we see an anchor. This
// let's user bookmark specific tab selections. Motivated by Oral History Audio navbar.
//
// Uses jQuery here only for bootstrap 4 JS tabs which uses/requires it.

import domready from 'domready';
import * as bootstrap from 'bootstrap';

domready(function() {
  // if there's an #anchor in the URL referencing a bootstrap tab, make that tab selected.
  // should we limit to only certain data tags instead of all bootstrap tab links?
  var anchor = new URLSearchParams(window.location.hash.replace(/^#/, '')).get("tab");
  if (anchor) {
    var target = CSS.escape("#" + anchor);
    var tabEl = document.querySelector(
      `*[data-bs-toggle="tab"][href="${target}"], *[data-bs-toggle="tab"][data-bs-target="${target}"]`
    );
    if (tabEl) {
      bootstrap.Tab.getOrCreateInstance(tabEl).show();
    }
  }

  // when showing on a bootstrap tab, put the relevant ID in anchor,
  // without adding to browser history
  $(document).on("show.bs.tab", function(event) {
    var target = event.target.getAttribute("data-bs-target") || event.target.getAttribute("href");
    if (!target) { return; }

    var anchorValues = new URLSearchParams(window.location.hash.replace(/^#/, ''));
    anchorValues.set("tab", target.replace(/^#/, ""));
    window.history.replaceState(undefined, undefined, "#" + anchorValues.toString());
  });
});
