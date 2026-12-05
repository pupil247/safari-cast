// SafariCast background script: relays popup requests to the containing
// macOS app through native messaging. (In Safari the application id argument
// is ignored: messages always go to this extension's SafariWebExtensionHandler.)
const APP_ID = "com.pupil247.SafariCast";

browser.runtime.onMessage.addListener((message, sender, sendResponse) => {
  if (!message || message.target !== "native") return false;
  const { target, ...payload } = message;
  browser.runtime
    .sendNativeMessage(APP_ID, payload)
    .then((reply) => sendResponse(reply || { ok: false, error: "Réponse vide de l'app SafariCast" }))
    .catch((err) =>
      sendResponse({
        ok: false,
        code: "native_unavailable",
        error: "Impossible de joindre l'app SafariCast : " + (err && err.message ? err.message : String(err)),
      })
    );
  return true; // async response
});
