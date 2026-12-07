// Renders Cloudflare Turnstile into patron form placeholders
//
// Looks for a data-trigger='scihist-auto-cf-turnstile' placeholder, but only renders it
// (loading Cloudflare's script) on first focus inside its form, so pages where the form
// is never used (eg hidden tab on home page) never load Turnstile. A delegated listener
// on document also covers forms that arrive later, eg in blacklight modals.
//
// Server side logic is in TurnstileFormProtection.

const SCRIPT_URL = "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";
const SELECTOR = "[data-trigger='scihist-auto-cf-turnstile']:not([data-turnstile-rendered])";

let scriptLoaded;

function loadTurnstileScript() {
  scriptLoaded ||= new Promise((resolve, reject) => {
    const script = document.createElement("script");
    script.src = SCRIPT_URL;
    script.onload = resolve;
    script.onerror = reject;
    document.head.appendChild(script);
  });
  return scriptLoaded;
}

function renderTurnstile(el) {
  el.dataset.turnstileRendered = "true";
  const form = el.closest("form");
  let ready = false, waiting = false, interactive = false, submitter = null;

  // token ready, or gave up: let submit through, re-sending any held one (server shows any error)
  const release = () => {
    ready = true;
    if (waiting) {
      waiting = false;
      form.requestSubmit(submitter);
    }
  };

  // hold submits until token; stopPropagation keeps eg blacklight modal handler from submitting
  form.addEventListener("submit", (event) => {
    if (ready) return;
    event.preventDefault();
    event.stopPropagation();
    // give up waiting, unless user is being asked to complete a visible challenge
    if (!waiting) setTimeout(() => interactive || release(), 5000);
    waiting = true;
    submitter = event.submitter;
  });

  loadTurnstileScript().then(() => {
    window.turnstile.render(el, {
      sitekey: el.dataset.sitekey,
      // invisible unless Cloudflare needs user interaction; then add spacing around it
      appearance: "interaction-only",
      "before-interactive-callback": () => { interactive = true; el.classList.add("my-3"); },
      callback: release,
      "expired-callback": () => { ready = false; }, // turnstile auto-refreshes
      "error-callback": release
    });
  }).catch(release);
}

document.addEventListener("focusin", (event) => {
  const el = event.target.closest?.("form")?.querySelector(SELECTOR);
  if (el) renderTurnstile(el);
});
