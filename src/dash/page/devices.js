// The Devices tab: my own devices, and which Wi-Fi they may join.
const NOT_AN_ADDRESS = "That is not a Wi-Fi address. It looks like 1a:2b:3c:4d:5e:6f.";

function drawDevices() {
  byId("saving").hidden = data.turning !== "devices";
  byId("device-failed").hidden = data.failed !== "devices" || !!data.turning;
  fill("nets", data.nets.map(netSection));
}

function netSection(net) {
  const section = make("section");
  const head = make("div", "", "head");
  section.append(head);
  if (!net.locked) {
    head.append(make("h2", net.name));
    section.append(make("p", "Not locked. Anyone with the password can join.", "note"));
    return section;
  }
  const add = make("button", "Add device", "link");
  add.disabled = !!data.turning;
  add.onclick = () => askNewDevice(net);
  head.append(make("h2", `${net.name} (${net.devices.length})`), add);
  const list = make("ul");
  list.append(...net.devices.map((device) => deviceRow(net, device)));
  section.append(make("p", "Only these devices can join.", "note"), list);
  return section;
}

function deviceRow(net, device) {
  const name = device.name || "Unknown device";
  const status = device.online ? "Connected" : "Disconnected";
  const limit = device.limit ? `, ${device.limit} Mbps limit` : "";
  const remove = makeButton("Remove", () => askRemoveDevice(net, device, name));
  remove.disabled = !!data.turning;
  // Hide it but keep the space, so the buttons stay lined up.
  if (device.me || net.devices.length === 1) remove.style.visibility = "hidden";
  const buttons = make("div", "", "row");
  buttons.append(
    makeButton("Rename", () => askDeviceName(net, device)),
    makeButton("Speed", () => askDeviceSpeed(net, device, name)),
    remove,
  );
  const item = make("li");
  item.append(
    nameAndNotes(name, [`${device.me ? "This device" : status}${limit}`, device.mac]),
    buttons,
  );
  return item;
}

function askNewDevice(net) {
  ask({
    title: `Add a device to ${net.name}`,
    text:
      `On the new device, open Settings, Wi-Fi, then the details of ${net.name}. ` +
      "Copy its Wi-Fi address. Each Wi-Fi network has its own, so use the one shown there.",
    yes: "Add",
    input: { label: "Name" },
    second: { label: "Wi-Fi address", value: "", max: 24 },
    onYes: ({ text, second }) => {
      const digits = second.toLowerCase().replace(/[^0-9a-f]/g, "");
      if (digits.length !== 12) {
        toast(NOT_AN_ADDRESS, true);
        return;
      }
      send("adddevice", {
        macs: [digits.match(/../g).join(":")],
        done: `Adding ${plain(text)}`,
        fields: { net: net.id, name: plain(text) },
      });
    },
  });
}

function askDeviceName(net, device) {
  ask({
    title: "Name this device",
    text: "For example, Old phone.",
    yes: "Save",
    input: { value: device.name },
    onYes: ({ text }) =>
      send("namedevice", {
        macs: [device.mac],
        done: "Name saved",
        fields: { net: net.id, name: plain(text) },
      }),
  });
}

function askDeviceSpeed(net, device, name) {
  const isOther = device.limit > 0 && !SPEEDS.includes(device.limit);
  ask({
    title: `Speed for ${name}`,
    text: "The most it can use, for downloads and for uploads.",
    yes: "Save",
    choose: "speed",
    time: isOther ? "other" : device.limit,
    onYes: ({ time }) =>
      send("limit", {
        macs: [device.mac],
        value: time,
        done: +time ? `${name} can use ${+time} Mbps` : `No limit for ${name}`,
        fields: { net: net.id },
      }),
  });
  if (isOther) byId("ask-days").value = device.limit;
  choiceChanged();
}

function askRemoveDevice(net, device, name) {
  ask({
    title: `Remove ${name}?`,
    text: `It can no longer join ${net.name}, even with the password.`,
    yes: "Remove",
    onYes: () =>
      send("dropdevice", {
        macs: [device.mac],
        done: `Removing ${name}`,
        fields: { net: net.id },
      }),
  });
}
