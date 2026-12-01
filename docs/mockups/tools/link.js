// node link.js <siteDir>   (site served at http://127.0.0.1:8766/)
// Adds click-through links (data-goto) to every prerendered screen.
const { chromium } = require('playwright');
const fs = require('fs'); const path = require('path');
const site = process.argv[2];

const APP_NAV = { Home: 2, Leads: 3, Admissions: 7, More: 8 };
const CONSOLE_NAV = { Dashboard: 155, Institutions: 156, Billing: 160, 'Support access': 164, Announcements: 161, Inbox: 162, 'Packs & flags': 166, 'Audit log': 163, 'Platform admins': 165, Settings: 159 };

// back: where the back arrow goes. t: exact visible text -> screen. a: aria-label -> screen.
const M = {
  1: { t: { 'Send code': 64, 'Sign in with email and password': 71, 'Privacy policy': 146, 'Delete account': 147 } },
  2: { t: { 'See all': 3, 'Reports': 10, 'Tanvir Hasan': 4, 'Sumaiya Akter': 4, 'Rafiq Islam': 4, 'Mehedi Rahman': 4, 'Farzana Yeasmin': 4, 'Nusrat Jahan': 44, 'Arif Hossain': 44, 'Sadia Islam': 44, '7-day streak': 46, 'Add a lead': 19, 'Review': 26 }, a: { 'Notifications, 12 unread': 12, 'Add a lead': 19 } },
  3: { a: { 'Board view': 9, 'Filters, 1 on': 28, 'Add a lead': 19 } },
  4: { back: 3, t: { 'Call': 5, 'WhatsApp': 39, 'SMS': 11, 'Mark admitted': 20, 'Not Now': 21, 'Change': 23, 'Admission chance · Likely': 44, 'Changes': 48, 'View more': 48 } },
  5: { t: { 'Skip': 4 } },
  6: { back: 7, t: { 'Take payment': 24, 'Receipt': 25, 'Cancel admission': 27 } },
  8: { t: { 'Alerts': 12, 'WhatsApp': 40, 'Templates': 37, 'Concessions': 26, 'Reports': 10, 'Admission contribution': 45, 'Leaderboard': 46, 'Referrals': 16, 'SMS Center': 11, 'Call log sync': 51, 'Form inbox': 59, 'Security': 14, 'Help & tips · Practice mode': 77, 'Contact support': 76, 'Sign out': 1, 'Delete my account': 79, 'Privacy policy': 146, 'Version 1.0.0': 73, 'Nadia Sultana': 74, 'Switch ⇄': 66, 'Appearance': 85 } },
  9: { back: 3 }, 10: { back: 8 }, 11: { back: 8, t: { 'Use a template': 37 } },
  12: { back: 2, t: { 'Mizan handed you 6 leads': 33, 'Concession request · Tanvir Hasan': 26, 'Add a note to the call with Rafiq Islam': 5, '5 new leads from the apply form': 3 } },
  13: { back: 8, t: { '⬇ Export': 35 } }, 14: { back: 8 }, 15: { back: 85 },
  16: { back: 8, t: { 'Add as lead': 19 } }, 17: { t: { 'Show QR': 148 } }, 18: { back: 85 },
  19: { back: 3, t: { 'Save': 4, 'Save and add another': 19 } },
  20: { t: { 'Mark admitted': 6 } }, 21: { t: { 'Move to Not Now': 4, 'Cancel': 4 } }, 22: { t: { 'Hand over': 33 } }, 23: { t: { 'Save visit': 4 } },
  24: { t: { 'Save and make receipt': 25 } }, 25: { back: 6 }, 26: { back: 2 }, 27: { t: { 'Cancel admission': 7, 'Keep': 6 } },
  28: { t: { 'Show 48 leads': 3, 'Clear': 3 } }, 29: { back: 8, t: { 'Review': 30 } }, 30: { back: 29, t: { 'Merge': 4 } }, 31: { back: 8 }, 32: { back: 4 },
  33: { back: 12, t: { 'Call': 5 } }, 34: { back: 8, t: { 'Add 2 leads': 3 } }, 35: { t: { 'Export': 8 } }, 36: { back: 6, t: { 'Save to Papers': 6, 'Retake': 36 } },
  37: { back: 8, t: { 'Form sale ends': 38, 'Welcome · বাংলা': 38, 'Fee details': 38, 'Visit reminder': 38, 'Papers needed': 38, '+ New': 38 } },
  38: { back: 37, t: { 'Approve': 37, 'Reject': 37 } }, 39: { t: { 'Welcome · বাংলা': 4, 'Fee details': 4, 'Visit reminder': 4 } },
  40: { back: 8, t: { 'Add lead': 19, 'Sadia Islam': 4, 'Tanvir Hasan': 4, 'Nusrat Jahan': 4 } }, 41: { back: 120 },
  42: { back: 2, t: { 'জিজ্ঞেস করুন': 43, 'নুসরাত জাহান': 4, 'আরিফ হোসেন': 4, 'সাদিয়া ইসলাম': 4 } }, 43: { back: 42, t: { 'Show the 8 leads': 3 } }, 44: { t: { 'Plan a visit': 23 } }, 45: { back: 8 },
  46: { back: 8 }, 47: { back: 8 }, 48: { back: 8, t: { 'Open': 4 } }, 49: { back: 10 },
  50: { back: 8 }, 51: { back: 8, t: { 'Continue': 50 } }, 52: { back: 85 }, 53: { back: 85 }, 54: { back: 8 }, 55: { back: 8 },
  56: { back: 85, t: { 'Rumana Ahmed': 57, 'Mizanur Hossain': 57, 'Nadia Sultana': 57, 'Rahim Islam': 57 } }, 57: { back: 56, t: { 'Hand over her leads': 22 } }, 58: { back: 56 },
  59: { back: 8, t: { 'Accept selected as leads': 3 } }, 60: { back: 107 },
  61: { back: 8, t: { 'Dhaka Education Fair': 17, 'Mirpur school seminar': 63, 'Open day': 62, '+ New event': 62 } }, 62: { back: 61, t: { 'Save event': 61 } }, 63: { back: 61 },
  64: { back: 1, t: { 'Verify': 66 } }, 65: { back: 1, t: { 'Continue': 80 } }, 66: { t: { 'Greenfield College': 2, 'Padma Polytechnic': 2, '+ Create a new institution': 65 } },
  67: { t: { 'Sign out': 1 } }, 68: { t: { 'Switch institution': 66, 'Contact support': 76 } },
  69: { t: { 'Try again': 3 } }, 70: { t: { 'Forgot PIN? Sign out': 1 } }, 71: { back: 1, t: { 'Verify': 66 } }, 72: { t: { 'Later': 2 } }, 73: { t: { 'Got it': 2 } },
  74: { back: 8, t: { 'Save': 8 } }, 75: { back: 14 }, 76: { back: 8 }, 77: { back: 8, t: { 'Practice mode': 78 } }, 78: { back: 77, t: { 'Enter practice mode': 2 } }, 79: { back: 8 },
  // Onboarding wizard in step order: 80 W1, 81 W2, 89 W3, 90 W4, 82 W5, 91 W6, 83 W7, 92 W8, 93 W9, 94 W10, 84 finish.
  80: { t: { 'Next': 81 } }, 81: { back: 80, t: { 'Next': 89 } }, 89: { t: { 'Next': 90, 'Back': 81 } }, 90: { t: { 'Next': 82, 'Back': 89 } },
  82: { back: 90, t: { 'Next': 91, 'Skip': 91 } }, 91: { t: { 'Next': 83, 'Back': 82 } }, 83: { back: 91, t: { 'Send 2 invites': 92, 'Skip': 92 } },
  92: { t: { 'Next': 93, 'Skip': 93 } }, 93: { t: { 'Next': 94, 'Skip': 94 } }, 94: { t: { 'Finish setup': 84, 'Back': 93 } }, 84: { t: { 'Set up': 92, 'Import': 93 } },
  85: { back: 8, t: { 'Institution profile': 80, 'Academic years & intakes': 95, 'Terminology & language': 114, 'Modules': 115, 'Programs, batches & seats': 96, 'Confirmation steps': 97, 'Admission fees & concessions': 99, 'Receipts & payment methods': 101, 'ID patterns': 102, 'Required papers': 103, 'Pipeline stages': 86, 'Custom fields & forms': 105, 'Assignment rules': 108, 'Lists': 113, 'Lead cards & score': 111, 'SMS company': 119, 'Message templates': 37, 'Messaging rules': 120, 'Notifications': 121, 'Members & invitations': 88, 'Roles & permissions': 87, 'Teams & branches': 123, 'Security policy': 135, 'Calls': 124, 'Import & export': 15, 'Change history': 134, 'Plan & billing': 18, 'Export all data & close': 136 } },
  86: { back: 85, t: { 'History': 134 } }, 87: { back: 85 }, 88: { back: 85, t: { '+ Invite': 83 } },
  106: { back: 85, t: { 'Preview': 139 } }, 135: { back: 85, t: { 'View': 56 } }, 136: { back: 85, t: { 'Prepare export': 85 } },
  129: { back: 85, t: { 'Add key': 129 } }, 130: { back: 85 }, 131: { back: 130 },
  139: { t: { 'আবেদন পাঠান': 140, 'গোপনীয়তা নীতি': 146 } }, 141: { t: { 'ভর্তি ফি পরিশোধ করুন': 152, '২টি কাগজ আপলোড করুন': 150 } },
  146: { t: { 'মেসেজ বন্ধ করুন': 143, 'তথ্য মুছে দিতে বলুন': 147 } }, 148: { t: { 'জমা দিন': 140 } }, 149: { t: { 'জমা দিন': 150 } },
  150: { t: { 'আপলোড': 151, 'আবার দিন': 151 } }, 151: { t: { 'বুক করুন': 152 } }, 152: { t: { 'অফার গ্রহণ': 153, 'না': 141 } },
  154: { t: { 'Verify and sign in': 155 } }, 157: { t: { 'Request support access': 164, 'Suspend': 168 } }, 158: { t: { 'Create and invite owner': 157 } },
  162: { t: { 'Request support access': 164 } }, 156: { t: { 'Export CSV': 156 } }
};
// Settings screens 95-138 not listed above go back to the hub.
for (let n = 95; n <= 138; n++) if (!M[n]) M[n] = { back: 85 }; else if (!M[n].back) M[n].back = 85;

const CSS = '<style id="proto">[data-goto]{cursor:pointer}[data-goto]:hover{outline:2px solid rgba(42,71,184,.55);outline-offset:2px}</style>';

(async () => {
  const list = JSON.parse(fs.readFileSync(path.join(site, 'screens.json'), 'utf8'));
  const browser = await chromium.launch();
  const page = await browser.newPage();
  let total = 0;
  for (const s of list) {
    const file = path.join(site, 'screens', s.id + '.html');
    await page.goto('http://127.0.0.1:8766/screens/' + s.id + '.html');
    const rule = M[s.n] || {};
    const res = await page.evaluate(({ rule, n, APP_NAV, CONSOLE_NAV }) => {
      const CLICK = 'a, button, .k-row, .k-btn, .k-chip, .r, .tile, .mi, .item, .act, .inv, .m, .pay, .feed, .n, .row, .td, .note';
      const norm = (t) => t.replace(/\s+/g, ' ').trim();
      let count = 0;
      const set = (el, to) => { if (!el || !to || to === n) return; el.setAttribute('data-goto', String(to)); if (el.tagName === 'A') el.setAttribute('href', '#'); count++; };
      const all = [...document.body.querySelectorAll('*')].filter((e) => e.tagName !== 'SCRIPT' && e.tagName !== 'STYLE');
      // exact text matches: deepest element whose whole text equals the key
      for (const [key, to] of Object.entries(rule.t || {})) {
        const hits = all.filter((e) => norm(e.textContent) === key && ![...e.children].some((c) => norm(c.textContent) === key));
        for (const h of hits) set(h.closest(CLICK) || h, to);
      }
      for (const [key, to] of Object.entries(rule.a || {})) {
        document.querySelectorAll('[aria-label="' + key + '"]').forEach((e) => set(e.closest('a,button') || e, to));
      }
      // back arrow
      if (rule.back) {
        document.querySelectorAll('path').forEach((p) => {
          if (p.getAttribute('d') === 'M15 18l-6-6 6-6') { const host = p.closest('a, button, span'); if (host) set(host, rule.back); }
        });
      }
      // bottom tab bar in app screens
      document.querySelectorAll('nav[aria-label="Main"] a').forEach((a) => { const to = APP_NAV[norm(a.textContent)]; if (to) set(a, to); });
      // console side menu
      document.querySelectorAll('nav[aria-label="Console"] a, .mi').forEach((a) => {
        const label = norm(a.textContent).replace(/\d+$/, '').trim();
        const to = CONSOLE_NAV[label]; if (to) set(a, to);
      });
      if (!document.getElementById('proto')) document.head.insertAdjacentHTML('beforeend', '<style id="proto">[data-goto]{cursor:pointer}[data-goto]:hover{outline:2px solid rgba(42,71,184,.55);outline-offset:2px}</style>');
      return { count, html: '<!doctype html>' + document.documentElement.outerHTML };
    }, { rule, n: s.n, APP_NAV, CONSOLE_NAV });
    fs.writeFileSync(file, res.html);
    total += res.count;
    const links = (res.html.match(/data-goto="/g) || []).length;
    if (links === 0) console.log('no links:', s.n, s.name);
  }
  await browser.close();
  console.log('links set this run:', total);
})();
