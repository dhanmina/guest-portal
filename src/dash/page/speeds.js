// How fast each guest is right now. The router only counts bytes, so two looks make a speed.
const AVERAGE = 6; // seconds, so the number does not jump too much
let looks = [];

function noteTraffic(look) {
  // After a restart the router's clock begins again.
  if (looks.length && look.at <= looks[looks.length - 1].at) looks = [];
  looks.push(look);
  while (looks.length > 2 && look.at - looks[1].at >= AVERAGE) looks.shift();
  document.querySelectorAll("[data-speed]").forEach((line) => {
    line.textContent = speedWords(line.dataset.speed);
  });
}

// The words for one guest. A device that just came back starts from zero, so it waits.
function speedWords(mac) {
  const last = looks[looks.length - 1];
  const first = looks.find((look) => look.use[mac]);
  if (!last || !last.use[mac] || first === last || last.at - first.at > 4 * AVERAGE) {
    return "Speed: one moment";
  }
  const [down, up] = [0, 1].map((i) => {
    const bytes = last.use[mac][i] - first.use[mac][i];
    return bytes < 0 ? 0 : (bytes * 8) / 1e6 / (last.at - first.at);
  });
  return `Download ${mbps(down)}, upload ${mbps(up)}`;
}

function mbps(speed) {
  if (speed < 0.05) return "0 Mbps";
  return `${speed < 10 ? speed.toFixed(1) : Math.round(speed)} Mbps`;
}

function speedLine(mac) {
  const line = make("small", speedWords(mac));
  line.dataset.speed = mac;
  return line;
}
