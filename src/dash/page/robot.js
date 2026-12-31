// The robot at the top. He walks, looks around, jumps and sleeps.
const robot = byId("bot");
let robotAt = 0; // Where he is, in pixels from his place on the right.
let robotPlan = []; // What he does next.
let robotTimer;
let robotDid = "";
let guestsBefore;

function nextMove() {
  if (!robotPlan.length) robotPlan = newPlan();
  const step = robotPlan.shift();
  if (step.to === undefined) {
    robot.className = step.pose;
    robotTimer = setTimeout(nextMove, step.ms);
    return;
  }
  const distance = Math.abs(step.to - robotAt);
  const ms = Math.max(1, distance * 26);
  const steps = Math.max(1, Math.round(distance / 3));
  robot.className = step.to < robotAt ? "walk left" : "walk";
  robot.style.transition = `transform ${ms}ms steps(${steps})`;
  robot.style.setProperty("--x", `${step.to}px`);
  robotAt = step.to;
  robotTimer = setTimeout(nextMove, ms);
}

function newPlan() {
  if (data && data.wifi === "off") return [{ pose: "nap", ms: 4000 }];
  // After anything else, he walks first.
  robotDid = robotDid === "walk" ? randomMove() : "walk";
  switch (robotDid) {
    case "nap":
      return [
        { pose: "nap", ms: 12000 },
        { pose: "", ms: 1000 },
      ];
    case "hop":
      return [{ pose: "hop", ms: 1500 }];
    case "look":
      return [
        { pose: "side left", ms: 900 },
        { pose: "side", ms: 900 },
        { pose: "side left", ms: 600 },
        { pose: "", ms: 1200 },
      ];
    case "wait":
      return [{ pose: "", ms: 3000 }];
    default:
      return walkSomewhere();
  }
}

// He sleeps more at night.
function randomMove() {
  const chance = Math.random();
  if (chance < (byId("sky").classList.contains("night") ? 0.16 : 0.06)) return "nap";
  if (chance < 0.26) return "hop";
  if (chance < 0.42) return "look";
  if (chance < 0.52) return "wait";
  return "walk";
}

function walkSomewhere() {
  const farthest = parseFloat(getComputedStyle(robot).getPropertyValue("--far")) || -96;
  let to;
  do {
    to = Math.round((Math.random() * farthest) / 3) * 3;
  } while (Math.abs(to - robotAt) < Math.min(30, -farthest / 4));
  return [{ to }, { pose: to < robotAt ? "side left" : "side", ms: 500 }];
}

function celebrate() {
  if (robot.classList.contains("party")) return;
  // Stop where he is, even in the middle of a walk.
  robotAt = new DOMMatrix(getComputedStyle(robot).transform).m41;
  clearTimeout(robotTimer);
  robot.style.transition = "none";
  robot.style.setProperty("--x", `${robotAt}px`);
  robot.className = "hop party";
  robotPlan = [];
  robotDid = "hop";
  robotTimer = setTimeout(nextMove, 1900);
}

function celebrateNewGuest() {
  const macs = data.guests.map((guest) => guest.mac);
  if (guestsBefore && macs.some((mac) => !guestsBefore.has(mac))) celebrate();
  guestsBefore = new Set(macs);
}

function startRobot() {
  if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;
  robot.onclick = celebrate;
  robotTimer = setTimeout(nextMove, 1500);
}
