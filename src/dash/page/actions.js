// What each button does. The name is the one in data-do, in the HTML.
const ACTIONS = {
  // Home
  copy: () => copy(data.code),
  newcode: askNewCode,
  fullspeed: () => send("alltries", { done: "Everyone has their tries back" }),
  theme: switchTheme,
  // Guests
  newvisit: askNewVisit,
  all: () => tickAll(data.guests),
  allpast: tickAllPast,
  more: () => {
    showAllPast = !showAllPast;
    draw();
  },
  // The panel for ticked guests
  none: () => {
    ticked = {};
    draw();
  },
  move: askMove,
  rename: askGuestName,
  signout: askSignOut,
  forget: askForget,
  block: askBlock,
  // Settings
  wifi: switchWifi,
  speed: askGuestSpeed,
  master: askMasterCode,
  show: () => {
    showMaster = !showMaster;
    draw();
  },
  logout: () => {
    data = null;
    send("logout");
  },
  demo: () => {
    ticked = {};
    send("demo", { done: "Made-up guests are back" });
  },
};

// Open the full list first, so I can see everything I tick.
function tickAllPast() {
  showAllPast = true;
  tickAll(data.past);
}

function askNewCode() {
  ask({
    title: "Make a new daily code?",
    text: "The old one stops working. Guests who are already signed in stay online.",
    yes: "New code",
    onYes: () => send("newcode", { done: "New daily code is ready" }),
  });
}

function askNewVisit() {
  ask({
    title: "New visit",
    text: "A group shares one code. For one person, tick One device at a time.",
    yes: "Make a code",
    input: { label: "Name" },
    choose: "time",
    time: "5",
    oneDevice: true,
    onYes: ({ text, time, noEnd, oneDevice }) =>
      send("newvisit", {
        value: time,
        done: `${plain(text)} has a code`,
        fields: { name: plain(text), open: noEnd, one: oneDevice },
      }),
  });
}

function askGuestName() {
  const guest = tickedGuests()[0];
  ask({
    title: "Name this device",
    text: "For example, Anna iPhone.",
    yes: "Save",
    input: { value: guest.name },
    onYes: ({ text }) => {
      ticked = {};
      send("name", { macs: [guest.mac], value: text, done: "Name saved" });
    },
  });
}

// Asks first, then does it to everyone who is ticked.
function askAboutTicked(action, { title, text, yes, done }) {
  const macs = tickedMacs();
  ask({
    title,
    text,
    yes,
    onYes: () => {
      ticked = {};
      send(action, { macs, done });
    },
  });
}

function askSignOut() {
  const who = tickedTitle();
  askAboutTicked("signout", {
    title: `Sign out ${who}?`,
    text: "They will need a code to get back online.",
    yes: "Sign out",
    done: `Signed out ${who}. The login page shows in a few seconds.`,
  });
}

function askForget() {
  const who = tickedTitle();
  askAboutTicked("forget", {
    title: `Remove ${who}?`,
    text: "This deletes the name and visits. They can still join again with a code.",
    yes: "Remove",
    done: `Removed ${who}`,
  });
}

function askBlock() {
  const who = tickedTitle();
  askAboutTicked("block", {
    title: `Block ${who}?`,
    text:
      "They cannot get online until you unblock them. If they used the daily code, it changes too. " +
      "Visit codes stay the same, and everyone else stays online.",
    yes: "Block",
    done: `Blocked ${who}`,
  });
}
