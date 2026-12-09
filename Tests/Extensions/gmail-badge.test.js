// Checks the Gmail badge extension's counting against a fake page: node Tests/Extensions/gmail-badge.test.js
// It fakes just enough of the page (Gmail's logo and the sidebar's Inbox link, the title) and navigator
// to run badge.js.
const path = require("path");

const calls = [];   // badges set, 0 for cleared
let label = null, title = "Gmail";
global.document = {
  get title() { return title; },
  // the logo links to the Inbox too, labeled "Gmail", and comes first: only a selector limited to the
  // sidebar's navigation gets the Inbox link
  querySelector: (sel) => {
    if (!sel.includes('[role="navigation"]')) return { getAttribute: () => "Gmail" };
    return label === null ? null : { getAttribute: () => label };
  },
};
// Node has a navigator of its own, so define over it
Object.defineProperty(globalThis, "navigator", {
  configurable: true,
  value: {
    setAppBadge: (n) => (calls.push(n), Promise.resolve()),
    clearAppBadge: () => (calls.push(0), Promise.resolve()),
  },
});
global.MutationObserver = class { observe() {} };
let tick;
global.setInterval = (f) => (tick = f);

require(path.join(__dirname, "../../Extensions/GmailBadge/badge.js"));

const page = (inboxLabel, pageTitle = title) => { label = inboxLabel; title = pageTitle; tick(); };
page("Inbox 3 unread");                                 // 3
page("Inbox 3 unread");                                 // unchanged: not set again
page("Posteingang 1.234 ungelesen");                    // another language, a thousands separator: 1234
page("Inbox");                                          // nothing unread: cleared
page(null, "Inbox (7) - someone@example.com - Gmail");  // no sidebar: the title's count
page(null, "Sent Mail - Gmail");                        // no count anywhere: left as it is

const want = [3, 1234, 0, 7];
setTimeout(() => {
  const ok = JSON.stringify(calls) === JSON.stringify(want);
  console.log(ok ? "gmail badge: ok" : `gmail badge: got ${JSON.stringify(calls)}, want ${JSON.stringify(want)}`);
  process.exit(ok ? 0 : 1);
}, 50);
