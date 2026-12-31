// The Home tab, the tabs themselves, and the list of guests who are waiting.
const NET_ORDER = { main: 1, open: 2, guest: 3 };

function drawHome() {
  byId("demo").hidden = !data.demo;
  byId("logout").hidden = !!data.demo;
  fill(
    "code",
    data.code.split("").map((digit) => make("span", digit)),
  );
  byId("code-left").textContent = `${hoursAndMinutes(data.midnight - data.now)} left`;
  byId("slow").hidden = !data.slow;
  byId("used").hidden = data.used < 5e5;
  byId("used").textContent = `All guests used ${sizeOf(data.used)} today.`;
  drawConnected();
}

// Every Wi-Fi network, and who is connected to it.
function drawConnected() {
  let total = 0;
  const order = (net) => NET_ORDER[net.id] || 4;
  const nets = data.air.slice().sort((a, b) => order(a) - order(b));
  fill(
    "air",
    nets.map((net) => {
      const { names, withoutCode } = whoIsOn(net);
      total += names.length;
      const nobody = withoutCode ? "Nobody signed in" : "Nobody";
      const item = make("li");
      item.append(
        nameAndNotes(net.name, [
          groupNames(names) || nobody,
          withoutCode && `${countDevices(withoutCode)} without a code yet`,
        ]),
      );
      return item;
    }),
  );
  byId("air-count").textContent = `Connected (${total})`;
}

function whoIsOn(net) {
  if (net.id !== "guest") {
    return { names: net.on.map((device) => device.name || "Unknown device"), withoutCode: 0 };
  }
  const connected = new Set(net.on.map((device) => device.mac));
  const signedIn = data.guests.filter((guest) => connected.has(guest.mac));
  return { names: signedIn.map(titleOf), withoutCode: net.on.length - signedIn.length };
}

function drawTabs() {
  let current = location.hash.slice(1);
  if (current !== "guests" && current !== "devices") current = "home";
  ["home", "guests", "devices"].forEach((name) => {
    byId(`tab-${name}`).hidden = name !== current;
  });
  document.querySelectorAll("[data-tab]").forEach((element) => {
    if (element.dataset.tab === current) element.setAttribute("aria-current", "page");
    else element.removeAttribute("aria-current");
  });
  byId("waiting-box").hidden = !data.waiting.length || current === "devices";
}

function openTab(name) {
  history.replaceState(null, "", `#${name}`);
  ticked = {};
  draw();
  window.scrollTo(0, 0);
}

// Guests who are showing a QR now.
function drawWaiting() {
  byId("waiting-count").textContent = `Waiting (${data.waiting.length})`;
  fill(
    "waiting",
    data.waiting.map((guest) => {
      const item = make("li");
      item.append(
        nameAndNotes(`Number ${guest.number}`, [guest.name, guest.mac]),
        makeButton("Let in", () => askAboutQr(guest.let)),
      );
      return item;
    }),
  );
}
