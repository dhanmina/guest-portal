// The settings under the guests: the guest Wi-Fi, its speed, and the master code.
let showMaster = false;

function drawSettings() {
  drawWifi();
  drawSpeed();
  byId("master").textContent = data.master
    ? `${showMaster ? data.master : "******"}, 7 days`
    : "Not set yet";
  byId("set-master").textContent = data.master ? "Change" : "Set a code";
  button("show").hidden = !data.master;
  button("show").textContent = showMaster ? "Hide" : "Show";
}

function drawWifi() {
  const isOn = data.wifi === "on";
  const turning = data.turning === "devices" ? "" : data.turning;
  byId("home-off").hidden = data.wifi !== "off" || !!turning;
  byId("wifi").hidden = !data.wifi;
  byId("wifi-title").textContent = turning ? `Turning @WIFI@ ${turning}` : `@WIFI@ is ${data.wifi}`;
  byId("wifi-do").disabled = !!data.turning;
  byId("wifi-do").className = isOn || turning ? "" : "main";
  let action = isOn ? "Turn off" : "Turn on";
  let note = isOn ? "Visitors join with a code" : "Codes and visits are kept";
  if (turning) {
    action = "Wait";
    note = "This can take a minute. Your other Wi-Fi may drop for a moment.";
  }
  byId("wifi-do").textContent = action;
  byId("wifi-note").textContent = note;
  byId("wifi-failed").hidden = !data.failed || data.failed === "devices" || !!turning;
  byId("wifi-failed").textContent = `Turning it ${data.failed} did not work, so it was put back.`;
}

function drawSpeed() {
  const [each, total] = data.speed.split("|");
  byId("speed").hidden = !total;
  byId("speed-now").textContent = each
    ? `${each} Mbps each, ${total} in total`
    : `${total} Mbps, shared by everyone`;
}

function askGuestSpeed() {
  const [each, total] = data.speed.split("|");
  ask({
    title: "Speed limits in Mbps",
    text: "Each device gets up to the first number. All guests together never go over the second.",
    yes: "Save",
    input: { label: "Each device", value: each || "8", numeric: true },
    second: { label: "Everyone together", value: each ? total : "30", max: 3, numeric: true },
    onYes: ({ text, second }) =>
      send("speed", { value: text, done: "Speed limits are saved", fields: { all: second } }),
  });
}

function askMasterCode() {
  ask({
    title: "New master code",
    text: "6 digits. Devices already using it stay signed in.",
    yes: "Save",
    input: { numeric: true },
    onYes: ({ text }) => send("master", { value: text, done: "Master code changed" }),
  });
}

function switchWifi() {
  if (data.wifi !== "on") {
    send("wifi", { value: "on" });
    return;
  }
  ask({
    title: "Turn off @WIFI@?",
    text: "Nobody can see it anymore, and everyone on it goes offline. Codes and visits are kept.",
    yes: "Turn off",
    onYes: () => send("wifi", { value: "off" }),
  });
}
