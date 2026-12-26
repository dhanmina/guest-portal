// Turns numbers and times into words. Times are in seconds.
const countDevices = (count) => (count === 1 ? "1 device" : `${count} devices`);
const titleOf = (guest) => guest.name || (guest.group ? `${guest.group} device` : "Unknown device");
const sameText = (a, b) => a.toLowerCase() === b.toLowerCase();

// The router keeps plain letters only, so é becomes e.
const plain = (text) =>
  String(text)
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "");

const shortDay = (time) =>
  new Date(time * 1000).toLocaleDateString("en-US", {
    weekday: "short",
    month: "short",
    day: "numeric",
  });

const clockTime = (time) =>
  new Date(time * 1000).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });

const hasNoEnd = (time) => time > 2147000000;

// Midnight counts as the day before, so "until Dec 30" means all of Dec 30.
function untilWhen(time) {
  if (hasNoEnd(time)) return "the visit ends";
  if ((time - data.midnight) % DAY && time < data.midnight + DAY) return clockTime(time);
  if (time <= data.midnight) return "tonight";
  return shortDay(time - 60);
}

function timeLeft(time) {
  if (hasNoEnd(time)) return "No end date";
  const seconds = time - data.now;
  if (seconds >= 2 * DAY) return `${Math.floor(seconds / DAY)} days`;
  if (seconds >= 2 * HOUR) return `${Math.floor(seconds / HOUR)} hours`;
  const minutes = Math.max(1, Math.floor(seconds / 60));
  if (minutes < 60) return `${minutes} min`;
  return minutes > 60 ? `1 hour ${minutes - 60} min` : "1 hour";
}

// For example: 5 hours 20 min
function hoursAndMinutes(seconds) {
  const total = Math.max(1, Math.ceil(seconds / 60));
  const hours = Math.floor(total / 60);
  const minutes = total % 60;
  const words = [];
  if (hours) words.push(hours === 1 ? "1 hour" : `${hours} hours`);
  if (minutes) words.push(`${minutes} min`);
  return words.join(" ");
}

function whenItWas(time) {
  let date = shortDay(time);
  if (time >= data.midnight - 2 * DAY) date = "yesterday";
  if (time >= data.midnight - DAY) date = "today";
  return `${date}, ${clockTime(time)}`;
}

const sizeOf = (bytes) =>
  bytes >= 1e9 ? `${(bytes / 1e9).toFixed(1)} GB` : `${Math.round(bytes / 1e6)} MB`;

// Leaves out amounts that are too small to matter.
function dataUsed(guest) {
  const words = [];
  if (guest.today >= 5e5) words.push(`${sizeOf(guest.today)} today`);
  if (guest.month - guest.today >= 5e5) words.push(`${sizeOf(guest.month)} this month`);
  return words.join(", ");
}

// Counts names that are there twice, for example: Miller family device x2
function groupNames(names) {
  const counts = {};
  names.forEach((name) => (counts[name] = (counts[name] || 0) + 1));
  return Object.entries(counts)
    .map(([name, count]) => (count > 1 ? `${name} x${count}` : name))
    .join(", ");
}
