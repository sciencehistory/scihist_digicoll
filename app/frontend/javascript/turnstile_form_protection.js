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

  loadTurnstileScript().then(() => {
    // submit waits for a token; disabled only once rendered, so a failed script load never sticks
    const submits = el.closest("form")?.querySelectorAll("[type='submit']") || [];
    const setSubmitsDisabled = (disabled) => submits.forEach((button) => { button.disabled = disabled; });
    setSubmitsDisabled(true);

    window.turnstile.render(el, {
      sitekey: el.dataset.sitekey,
      // invisible unless Cloudflare needs user interaction; then add spacing around it
      appearance: "interaction-only",
      "before-interactive-callback": () => el.classList.add("my-3"),
      callback: () => setSubmitsDisabled(false),
      "expired-callback": () => setSubmitsDisabled(true),
      "error-callback": () => setSubmitsDisabled(false) // let server show its error message
    });
  });
}

document.addEventListener("focusin", (event) => {
  const el = event.target.closest?.("form")?.querySelector(SELECTOR);
  if (el) renderTurnstile(el);
});
