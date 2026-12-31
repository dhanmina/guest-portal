// The Guests tab: one card for each visit, then the other guests, then the past ones.
const OTHER_WAYS_IN = [
  ["daily", "Daily code"],
  ["master", "Master code"],
  ["you", "Let in by you"],
  ["ended", "Visit has ended"],
];

let openCards = {}; // Cards I opened or closed myself.
let showAllPast = false;

function drawGuests() {
  const guests = data.guests.slice().sort((a, b) => b.online - a.online || b.joined - a.joined);
  const groups = groupByWay(guests);
  const cards = [
    ...data.visits.map((visit) => visitCard(visit, groups[visit.id] || [])),
    ...OTHER_WAYS_IN.filter(([way]) => groups[way]).map(([way, title]) =>
      otherCard(way, title, groups[way]),
    ),
  ];
  if (!cards.length) cards.push(nobodyCard());
  byId("count").textContent = `${guests.length === 1 ? "Guest" : "Guests"} (${guests.length})`;
  fill("guests", cards);
  drawPast();
  drawSimpleList("locked", data.locked, "Give tries back", (guest) =>
    send("tries", { macs: [guest.mac], done: `${titleOf(guest)} can try again` }),
  );
  drawSimpleList("blocked", data.blocked, "Unblock", (guest) =>
    send("unblock", { macs: [guest.mac], done: `${titleOf(guest)} is unblocked` }),
  );
  countDown();
}

// Puts guests who came in the same way together: by the id of their visit, or as in OTHER_WAYS_IN.
function groupByWay(guests) {
  const visits = new Set(data.visits.map((visit) => visit.id));
  const groups = {};
  guests.forEach((guest) => {
    const isOver = guest.via.startsWith("v") && !visits.has(guest.via);
    const way = isOver ? "ended" : guest.via;
    (groups[way] = groups[way] || []).push(guest);
  });
  return groups;
}

function visitCard(visit, guests) {
  const started = shortDay(+visit.id.slice(1)).split(", ")[1];
  const ends = hasNoEnd(visit.ends) ? ", no end date" : ` until ${untilWhen(visit.ends)}`;
  return card({
    key: visit.id,
    head: cardHead(visit.name, visit.code, [`From ${started}${ends}`, visitNote(visit)]),
    guests,
    row: (guest) => guestRow(guest, visit),
    buttons: visitButtons(visit),
  });
}

function visitNote(visit) {
  if (!visit.one) return visit.count ? "" : "No devices now";
  if (visit.count) return "One device at a time";
  return visit.mac ? "One device, not on now" : "One device, not used yet";
}

function visitButtons(visit) {
  const row = make("div", "", "row");
  row.append(
    makeButton("Copy", () => copy(visit.code)),
    makeButton("Time", () => askVisitTime(visit)),
    makeButton("Rename", () => askVisitName(visit)),
    makeButton("End", () => askEndVisit(visit)),
  );
  return row;
}

// Guests who did not use the code of a visit that is here now.
function otherCard(way, title, guests) {
  return card({
    key: way,
    head: cardHead(title, way === "daily" ? data.code : "", []),
    guests,
    row: (guest) => {
      const isOlder = way === "daily" && guest.code && guest.code !== data.code;
      return guestRow(guest, null, isOlder ? `Older code ${guest.code}` : "");
    },
  });
}

function nobodyCard() {
  const list = make("ul");
  list.append(
    make("li", "Nobody is signed in. New visit makes one code for a whole family.", "nobody"),
  );
  return list;
}

function cardHead(name, code, notes) {
  const head = make("div", "", "top");
  head.append(nameAndNotes(name, notes));
  if (code) head.append(make("span", code, "pass"));
  return head;
}

// A card starts closed when it has more than 3 devices. One with a ticked device stays open.
function card({ key, head, guests, row, buttons }) {
  const hasTicked = guests.some((guest) => ticked[guest.mac]);
  const isOpen = hasTicked || (key in openCards ? openCards[key] : guests.length <= 3);
  const list = make("ul", "", guests.length ? "card" : "card no-one");
  const top = make("li", "", "card-head");
  top.append(head);
  list.append(top);
  if (guests.length) {
    if (guests.length > 3 || !isOpen) {
      const online = guests.filter((guest) => guest.online).length;
      head.firstChild.append(make("small", `${countDevices(guests.length)}, ${online} connected`));
    }
    makeFoldable(key, top, head, isOpen, hasTicked);
  }
  if (buttons) {
    const item = make("li", "", "card-acts");
    item.append(buttons);
    list.append(item);
  }
  if (isOpen) list.append(...guests.map(row));
  return list;
}

function makeFoldable(key, top, head, isOpen, hasTicked) {
  head.querySelector("b").append(make("i", "", "arrow"));
  top.classList.toggle("open", isOpen);
  head.tabIndex = 0;
  head.setAttribute("role", "button");
  head.setAttribute("aria-expanded", isOpen);
  head.dataset.key = key;
  top.onclick = () => {
    if (hasTicked) return;
    openCards[key] = !isOpen;
    draw();
  };
  head.onkeydown = (event) => {
    if (event.key !== "Enter" && event.key !== " ") return;
    event.preventDefault();
    top.onclick();
    document.querySelector(`[data-key="${key}"]`).focus();
  };
}

function guestRow(guest, visit, note) {
  // Only show the end date if it is not the same as the visit's.
  const sameEnd = visit && visit.ends === guest.ends;
  const until = sameEnd || hasNoEnd(guest.ends) ? "" : `, until ${untilWhen(guest.ends)}`;
  let name = titleOf(guest);
  if (visit && !guest.name) name = "Unnamed device";
  if (visit && guest.name === visit.name) name = "Their device";
  return tickRow(guest, name, sameEnd ? "" : timeLeft(guest.ends), [
    `${guest.online ? "Connected" : "Disconnected"}${until}`,
    guest.online ? speedLine(guest.mac) : "",
    note,
    dataUsed(guest),
    guest.mac,
  ]);
}

const signedOutAt = (guest) => Math.max(guest.out, guest.last);

function drawPast() {
  const past = data.past.sort((a, b) => signedOutAt(b) - signedOutAt(a));
  byId("past-box").hidden = !past.length;
  byId("past-count").textContent =
    `${past.length === 1 ? "Past guest" : "Past guests"} (${past.length})`;
  byId("more").hidden = past.length <= 5;
  byId("more").textContent = showAllPast ? "Show fewer" : "Show all";
  fill(
    "past",
    (showAllPast ? past : past.slice(0, 5)).map((guest) => {
      const joined = guest.visits === 1 ? "Joined once" : `Joined ${guest.visits} times`;
      return tickRow(guest, titleOf(guest), joined, [
        `Signed out ${whenItWas(signedOutAt(guest))}`,
        dataUsed(guest),
        guest.mac,
      ]);
    }),
  );
}

// The lists of blocked devices, and of devices that are out of tries.
function drawSimpleList(id, guests, buttonText, onclick) {
  byId(`${id}-box`).hidden = !guests.length;
  fill(
    id,
    guests.map((guest) => {
      const item = make("li");
      const box = nameAndNotes(titleOf(guest), [guest.mac]);
      if (guest.wait) {
        const timer = make("small");
        timer.dataset.end = Date.now() / 1000 + guest.wait;
        box.firstChild.after(timer);
      }
      item.append(
        box,
        makeButton(buttonText, () => onclick(guest)),
      );
      return item;
    }),
  );
}

// How long devices that are out of tries still have to wait.
function countDown() {
  document.querySelectorAll("[data-end]").forEach((timer) => {
    const seconds = Math.ceil(timer.dataset.end - Date.now() / 1000);
    let text = `Try again in ${Math.floor(seconds / 60)} min ${seconds % 60} sec`;
    if (seconds >= data.lock) text = `Try again in ${Math.round(data.lock / 60)} min`;
    if (seconds <= 0) text = "Can try again now";
    timer.textContent = text;
  });
}

function askVisitTime(visit) {
  const isOne = visit.one || visit.count === 1;
  ask({
    title: `How long is ${visit.name} staying?`,
    text: `This changes it for ${isOne ? "their device" : "all their devices"}.`,
    yes: "Save",
    choose: "time",
    time: hasNoEnd(visit.ends) ? "open" : "5",
    onYes: ({ time, noEnd }) =>
      send("visitdays", {
        value: time,
        done: `${visit.name} is updated`,
        fields: { id: visit.id, open: noEnd },
      }),
  });
}

function askVisitName(visit) {
  ask({
    title: `Rename ${visit.name}`,
    text: "The code stays the same.",
    yes: "Save",
    input: { value: visit.name },
    onYes: ({ text }) =>
      send("visitname", {
        done: `${plain(text)} is the new name`,
        fields: { id: visit.id, name: plain(text) },
      }),
  });
}

function askEndVisit(visit) {
  const signedOut = visit.count ? ` and ${countDevices(visit.count)} will be signed out` : "";
  ask({
    title: `End ${visit.name}?`,
    text: `The code stops working${signedOut}.`,
    yes: "End visit",
    onYes: () => {
      ticked = {};
      send("endvisit", { done: `${visit.name} has ended`, fields: { id: visit.id } });
    },
  });
}
