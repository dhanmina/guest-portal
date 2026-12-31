// Ticking guests, and the panel at the bottom with what to do with them.
let ticked = {}; // The devices that are ticked, by their Wi-Fi address.
let scrollBefore = null;

const tickedGuests = () => data.guests.concat(data.past).filter((guest) => ticked[guest.mac]);
const tickedMacs = () => tickedGuests().map((guest) => guest.mac);
const tickedPast = () => data.past.some((guest) => ticked[guest.mac]);
const allTicked = (guests) => guests.length > 0 && guests.every((guest) => ticked[guest.mac]);

function tickedTitle() {
  const guests = tickedGuests();
  return guests.length === 1 ? titleOf(guests[0]) : countDevices(guests.length);
}

function tickAll(guests) {
  const untick = allTicked(guests);
  ticked = {};
  if (!untick) guests.forEach((guest) => (ticked[guest.mac] = 1));
  draw();
}

// Devices that are gone cannot stay ticked.
function forgetGoneTicks() {
  const macs = new Set(data.guests.concat(data.past).map((guest) => guest.mac));
  Object.keys(ticked).forEach((mac) => {
    if (!macs.has(mac)) delete ticked[mac];
  });
}

// A guest with a tick box. Used for guests and for past guests.
function tickRow(guest, name, side, notes) {
  const item = make("li");
  const label = make("label");
  const box = make("input");
  const texts = nameAndNotes(name, notes);
  const top = make("div", "", "name");
  texts.firstChild.replaceWith(top);
  top.append(make("b", name), make("span", side));
  box.type = "checkbox";
  box.checked = !!ticked[guest.mac];
  box.onchange = () => tick(guest, box.checked);
  label.append(box, texts);
  item.append(label);
  return item;
}

function tick(guest, isOn) {
  // Guests and past guests have different buttons, so only tick from one list.
  if (isOn && data.past.includes(guest) !== tickedPast()) ticked = {};
  if (isOn) ticked[guest.mac] = 1;
  else delete ticked[guest.mac];
  draw();
  uncoverTicked();
}

// Scroll a little if the panel covers the only device that is ticked.
function uncoverTicked() {
  const boxes = document.querySelectorAll("li label input:checked");
  if (boxes.length !== 1) return;
  const bottom = boxes[0].closest("li").getBoundingClientRect().bottom;
  const covered = bottom + byId("bar").offsetHeight - window.innerHeight;
  if (covered > 0) window.scrollBy({ top: covered, behavior: "smooth" });
}

function drawPanel() {
  const guests = tickedGuests();
  const isPast = tickedPast();
  byId("bar").hidden = !guests.length;
  showOnlyList(guests.length > 0, isPast);
  button("all").hidden = !data.guests.length;
  button("newvisit").hidden = guests.length > 0;
  button("all").textContent = allTicked(data.guests) ? "Deselect all" : "Select all";
  button("allpast").textContent = allTicked(data.past) ? "Deselect all" : "Select all";
  if (!guests.length) return;
  byId("picked").textContent = tickedTitle();
  byId("picked-more").textContent = panelNote(guests, isPast);
  byId("move").textContent = isPast ? "Let in" : "Move";
  button("signout").hidden = isPast;
  button("forget").hidden = !isPast;
  button("rename").hidden = guests.length !== 1;
}

function panelNote(guests, isPast) {
  const guest = guests[0];
  if (guests.length > 1) return guests.map(titleOf).join(", ");
  if (isPast) return `Signed out ${whenItWas(signedOutAt(guest))}`;
  const visit = data.visits.find((visit) => visit.id === guest.via);
  if (visit) return `Stays as long as ${visit.name}`;
  if (hasNoEnd(guest.ends)) return "No end date";
  return `Until ${untilWhen(guest.ends)}, ${timeLeft(guest.ends)} left`;
}

// While something is ticked, only its list shows. The list must not move under my finger.
function showOnlyList(isOn, isPast) {
  const classes = document.body.classList;
  if (classes.contains("picking") === isOn) return;
  const list = byId((isOn ? isPast : classes.contains("in-past")) ? "past" : "guests");
  const topBefore = list.getBoundingClientRect().top;
  const scroll = window.scrollY;
  classes.toggle("picking", isOn);
  classes.toggle("in-guests", isOn && !isPast);
  classes.toggle("in-past", isOn && isPast);
  // If I did not scroll since the first tick, go back to where I was.
  if (!isOn && scrollBefore && scrollBefore.after === scroll) {
    window.scrollTo(0, scrollBefore.before);
  } else {
    window.scrollBy(0, list.getBoundingClientRect().top - topBefore);
  }
  scrollBefore = isOn ? { before: scroll, after: window.scrollY } : null;
}
