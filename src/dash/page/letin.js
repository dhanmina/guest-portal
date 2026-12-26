// Letting someone in: from a scanned QR, from the waiting list, or guests I ticked.
let scannedSecret = ""; // The QR that still has to be sent to the router.
let askedSecret = ""; // The QR the window is about.

// The camera opens the dashboard with #let=secret. Returns true if it did.
function readScannedQr() {
  const match = location.hash.match(/^#let=([0-9a-f]+)$/);
  if (!match) return false;
  scannedSecret = match[1];
  history.replaceState(null, "", "#guests");
  return true;
}

// The router tells whose QR it is, and then the window opens.
function openScanned(answer) {
  if (answer.asked) {
    const { mac, host, old } = answer.asked;
    const typed = old ? `It just typed ${old}'s expired code. ` : "";
    askLetIn(
      {
        title: "Let this device in?",
        text: `${typed}${host ? `${host}, ` : ""}${mac}`,
        yes: "Let in",
        mac,
        visits: data.visits.filter((visit) => !visit.one || visit.mac !== mac),
      },
      answer.asked.name,
    );
  } else if (scannedSecret && !answer.error) {
    askAboutQr(scannedSecret);
  }
}

function askAboutQr(secret) {
  scannedSecret = "";
  askedSecret = secret;
  send("knocked", { fields: { let: secret } });
}

// Moves guests to another visit, or lets past guests back in.
function askMove() {
  const guests = tickedGuests();
  const isPast = tickedPast();
  const isOne = guests.length === 1;
  const sameVisit = guests.every((guest) => guest.via === guests[0].via);
  const current = sameVisit && !isPast ? guests[0].via : "";
  const letInTitle = isOne ? "Let this device in?" : "Let these devices in?";
  askLetIn(
    {
      title: isPast ? letInTitle : "Move to a visit?",
      text: tickedTitle(),
      yes: isPast ? "Let in" : "Move",
      macs: tickedMacs(),
      mac: isOne ? guests[0].mac : "",
      visits: data.visits.filter((visit) => !current || visit.id !== current),
    },
    isOne ? guests[0].name || "" : "",
  );
}

// who has the words for the window, the devices, and the visits they can join.
// Without macs, it is the device whose QR was scanned.
function askLetIn(who, name) {
  const many = !!who.macs && who.macs.length > 1;
  ask({
    title: who.title,
    text: who.text,
    yes: who.yes,
    input: { label: "Name", value: name },
    choose: "time",
    time: "0",
    onYes: (answer) => letIn(who, name, answer),
  });
  fill("ask-to", [
    ...(many ? [] : [makeOption("", "Just this device")]),
    ...who.visits.map((visit) =>
      makeOption(visit.id, `${visit.name}, ${countDevices(visit.count)}`),
    ),
    makeOption("new", "New visit, many devices"),
  ]);
  byId("ask-group").hidden = false;
  byId("ask-to").value = firstChoice(who, many);
  let before = "";
  byId("ask-to").onchange = () => {
    joinChanged(many, before);
    before = byId("ask-to").value;
    warnAboutName(who);
  };
  byId("ask-input").oninput = () => warnAboutName(who);
  byId("ask-to").onchange();
}

function firstChoice(who, many) {
  if (many) return byId("ask-to").options[0].value;
  return who.macs ? "" : lastVisit();
}

// Shows the boxes that this choice needs.
function joinChanged(many, before) {
  const joins = byId("ask-to").value;
  const isVisit = joins !== "" && joins !== "new";
  const twoNames = joins === "new" && !many;
  const name = byId("ask-input");
  const deviceName = byId("ask-all");
  byId("ask-label").textContent = nameLabel(joins, isVisit, many);
  name.hidden = isVisit && many;
  byId("ask-both").hidden = !twoNames;
  byId("ask-all-label").textContent = "Name of this device (optional)";
  deviceName.maxLength = 30;
  deviceName.inputMode = "text";
  // A new visit needs its own name, so what I typed becomes the device's name.
  if (twoNames && before !== "new") {
    deviceName.value = name.value;
    name.value = "";
  } else if (!twoNames && before === "new" && !many) {
    name.value = deviceName.value;
  }
  byId("ask-when").hidden = isVisit;
  byId("ask-other").hidden = isVisit || byId("ask-time").value !== "other";
  byId("ask-days").disabled = byId("ask-other").hidden;
}

function nameLabel(joins, isVisit, many) {
  if (isVisit) return many ? "" : "Name of this device (optional)";
  return joins === "new" ? "Name of the visit" : "Name";
}

// Someone with this name is online on another device, which would go offline.
function warnAboutName(who) {
  const name = plain(byId("ask-input").value).trim();
  const isOnline = (visit) =>
    data.guests.some(
      (guest) => guest.mac === visit.mac && guest.code === visit.code && guest.online,
    );
  const twin =
    !byId("ask-to").value &&
    data.visits.find(
      (visit) =>
        visit.one &&
        visit.mac &&
        visit.mac !== who.mac &&
        sameText(visit.name, name) &&
        isOnline(visit),
    );
  byId("ask-warn").hidden = !twin;
  byId("ask-warn").textContent = twin
    ? `${twin.name} is online on another device, and that one will go offline. ` +
      `To keep both, pick ${twin.name} in Add to.`
    : "";
}

function letIn(who, nameBefore, { text, second, time, noEnd }) {
  const name = plain(text).trim();
  const joins = byId("ask-to").value;
  const isNew = joins === "new";
  const visit = who.visits.find((visit) => visit.id === joins);
  const problem = visit ? "" : nameProblem(name, isNew);
  if (problem) {
    toast(problem);
    askLetIn(who, isNew ? second : nameBefore);
    byId("ask-to").value = joins;
    byId("ask-to").onchange();
    return;
  }
  const many = !!who.macs && who.macs.length > 1;
  let done = `${name}${isNew ? " has a visit" : " is online"}`;
  if (visit) {
    const device = name || (who.macs ? nameBefore : "") || "The device";
    done = `${many ? countDevices(who.macs.length) : device} joined ${visit.name}`;
  }
  ticked = {};
  send(who.macs ? "move" : "letin", {
    macs: who.macs || [],
    value: time,
    done,
    fields: {
      name,
      phone: isNew && !many ? plain(second) : "",
      open: noEnd,
      let: askedSecret,
      to: joins,
    },
  }).then(() => {
    if (!data.error) rememberVisit(isNew ? newestVisit(name) : joins);
  });
}

// Two visits cannot have the same name. A new visit cannot share one with a single device either.
function nameProblem(name, isNew) {
  if (!name) return isNew ? "Give the visit a name first." : "Give it a name first.";
  const isUsed = data.visits.some((visit) => (isNew || !visit.one) && sameText(visit.name, name));
  return isUsed ? `${name} already has a visit. Pick it in Add to, or use another name.` : "";
}

const newestVisit = (name) =>
  data.visits
    .filter((visit) => !visit.one && visit.name === name)
    .map((visit) => visit.id)
    .sort()
    .pop() || "";

// Remember the last family for 15 minutes, so their next phone needs only one tap.
function rememberVisit(id) {
  try {
    localStorage.setItem("group", `${id}|${data.now}`);
  } catch (error) {}
}

function lastVisit() {
  try {
    const [id, time] = (localStorage.getItem("group") || "").split("|");
    const isRecent = data.now - time < 900;
    return isRecent && data.visits.some((visit) => visit.id === id) ? id : "";
  } catch (error) {
    return "";
  }
}
