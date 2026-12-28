// Talks to the router. Everything on the page comes from data, which the router sends.
let data;
let lastMark = "";

const post = (fields) =>
  fetch(location.pathname, { method: "POST", body: new URLSearchParams(fields) }).then((answer) =>
    answer.json(),
  );

// Asks the router to do something, then shows everything again.
//   macs     the devices it is about
//   value    days, a code or a name
//   done     what to say when it worked
//   fields   anything else the router needs
//   quiet    true to say nothing when the router does not answer
function send(action = "", { macs = [], value = "", done = "", fields = {}, quiet = false } = {}) {
  return post({ action, macs: macs.join(","), value: plain(value), ...fields })
    .then((answer) => show(answer, done))
    .catch(() => {
      if (!quiet) toast("The router did not answer. Check that you are on your own Wi-Fi.");
    });
}

const refresh = (quiet) => send("", { quiet });

function show(answer, done) {
  byId("login").hidden = answer.need !== "login";
  byId("setup").hidden = answer.need !== "setup";
  byId("main").hidden = !!answer.need;
  if (answer.need === "reload") {
    refresh();
    return;
  }
  if (answer.need) {
    if (answer.error) toast(answer.error);
    return;
  }
  data = answer;
  draw();
  celebrateNewGuest();
  openScanned(answer);
  if (answer.error) toast(answer.error);
  else if (done) toast(answer.note ? `${done}. ${answer.note}` : done, answer.note);
}

// Don't change the page while I am doing something on it.
const isBusy = () =>
  !data || document.hidden || byId("ask").open || (!data.turning && tickedGuests().length > 0);

// Ask if anything changed first. Load everything only when it did.
function peek() {
  post({ action: "peek" })
    .then((answer) => {
      if (answer.use) noteTraffic(answer);
      if (isBusy() || (!answer.need && answer.mark === lastMark)) return;
      if (!answer.need) lastMark = answer.mark;
      refresh(true);
    })
    .catch(() => {});
}

// Check every 2 seconds, and load everything every 20. While the Wi-Fi is changing, load it every 4.
let checks = 0;

function check() {
  checks++;
  if (isBusy()) {
    // The speeds go on while I tick guests, because nothing moves then.
    if (data && !document.hidden && !byId("ask").open) peek();
    return;
  }
  if (data.turning) {
    if (checks % 2) refresh(true);
  } else if (checks % 10 === 0) refresh();
  else peek();
}

function signIn() {
  // Send the password as numbers, so special characters are not lost.
  const password = Array.from(new TextEncoder().encode(byId("pw").value))
    .map((byte) => byte.toString(16).padStart(2, "0"))
    .join("");
  byId("pw").value = "";
  post({ action: "login", pw: password }).then((answer) => {
    if (answer.need === "reload") refresh();
    else toast(answer.error);
  });
  return false;
}
