// Small helpers that every other file uses.
const byId = (id) => document.getElementById(id);
const button = (action) => document.querySelector(`[data-do=${action}]`);
const HOUR = 3600;
const DAY = 86400;

function make(tag, text, className) {
  const element = document.createElement(tag);
  if (text) element.textContent = text;
  if (className) element.className = className;
  return element;
}

function makeButton(text, onclick) {
  const element = make("button", text);
  element.onclick = onclick;
  return element;
}

function makeOption(value, text) {
  const element = make("option", text);
  element.value = value;
  return element;
}

// Puts these children in an element, instead of what was there.
const fill = (id, children) => byId(id).replaceChildren(...children);

// A name with small lines under it. Empty lines are left out.
function nameAndNotes(name, notes) {
  const box = make("div", "", "who");
  box.append(make("b", name));
  notes
    .filter(Boolean)
    .forEach((note) => box.append(note instanceof Node ? note : make("small", note)));
  return box;
}

let toastTimer;

function toast(text, isLong) {
  byId("toast").textContent = text;
  byId("toast").classList.add("on");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => byId("toast").classList.remove("on"), isLong ? 7000 : 3000);
}

function copy(code) {
  // The normal copy button needs https, so copy the old way.
  const area = make("textarea");
  area.value = code;
  area.style.position = "fixed";
  area.style.opacity = 0;
  document.body.append(area);
  area.select();
  const worked = document.execCommand("copy");
  area.remove();
  toast(worked ? `Copied ${code}` : `Could not copy. The code is ${code}`);
}
