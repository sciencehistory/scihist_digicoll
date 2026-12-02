// Support #anchor=X in the URL fragment, alongside other params like #tab=foo&anchor=X.
// Scrolls to element with id X, as the browser would for #X. Must be imported after
// tab_selection_in_anchor so a tab containing the element is already shown.
//
// Why use #anchor=X instead of plain #X? So it can be combined with other params in
// the fragment that other JS uses (tab=, t=, etc); the browser only handles a lone #X.

import domready from 'domready';

domready(function() {
  const id = new URLSearchParams(window.location.hash.replace(/^#/, '')).get("anchor");
  if (id) {
    document.getElementById(id)?.scrollIntoView({behavior: "instant"});
  }
});
