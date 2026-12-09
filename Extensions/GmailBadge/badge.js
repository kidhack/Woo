// Woo Gmail Badge: Gmail doesn't badge its Dock icon when installed as an app, so this does. It reads
// the Inbox's unread count from Gmail's sidebar (the Inbox link's label: "Inbox 3 unread" in English,
// a number in any language) and sets the app badge to it. No permissions, no network requests.
// Gmail's logo links to the Inbox too ("Gmail", no count) and comes first, hence the navigation.
(() => {
  let last = -1;

  function inboxUnread() {
    const link = document.querySelector('[role="navigation"] a[href$="#inbox"][aria-label]');
    if (link) {
      const digits = link.getAttribute("aria-label").replace(/\D/g, "");
      return digits ? parseInt(digits, 10) : 0;
    }
    // no sidebar (collapsed, or still loading): the page title has the count while the Inbox is open
    const m = document.title.match(/\((\d[\d.,\s]*)\)/);
    return m ? parseInt(m[1].replace(/\D/g, ""), 10) : null;
  }

  function update() {
    const n = inboxUnread();
    if (n === null || n === last || !("setAppBadge" in navigator)) return;
    last = n;
    (n > 0 ? navigator.setAppBadge(n) : navigator.clearAppBadge()).catch(() => { last = -1; });
  }

  let pending = false;
  new MutationObserver(() => {
    if (pending) return;
    pending = true;
    setTimeout(() => { pending = false; update(); }, 500);
  }).observe(document, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ["aria-label"] });
  setInterval(update, 10000);
  update();
})();
