// The window that asks something. There is only one, and ask() fills it in.
const SPEEDS = [5, 10, 20, 50];
const DAY_CHOICES = [1, 3, 5, 7];

// Opens the window. onYes gets { text, second, time, noEnd, oneDevice }.
//   title, text, yes   the words, and the text of the button
//   input              { label, value, numeric } for one text box
//   second             { label, value, max, numeric } for another one under it
//   choose             "time" or "speed", for the dropdown
//   time               what the dropdown starts with
//   oneDevice          true to show the tick box for one device at a time
function ask({ title, text, yes, input, second, choose, time, oneDevice, onYes }) {
  byId("ask-title").textContent = title;
  byId("ask-text").textContent = text;
  byId("ask-yes").textContent = yes;
  byId("ask-group").hidden = true;
  byId("ask-warn").hidden = true;
  setUpInput(input);
  setUpSecond(second);
  setUpChoices(choose, time);
  byId("ask-one-box").hidden = !oneDevice;
  byId("ask-one").checked = false;
  byId("ask").onclose = () => {
    window.scrollTo(0, scrolledTo);
    if (byId("ask").returnValue === "yes") onYes(answers(oneDevice));
  };
  openDialog();
}

function answers(oneDevice) {
  const time = byId("ask-time").value;
  return {
    text: byId("ask-input").value.trim(),
    second: byId("ask-all").value.trim(),
    time: time === "other" ? byId("ask-days").value.trim() : time,
    noEnd: time === "open" ? "1" : "",
    oneDevice: oneDevice && byId("ask-one").checked ? "1" : "",
  };
}

function setUpInput(input) {
  const box = byId("ask-input");
  box.oninput = null;
  box.hidden = !input;
  box.value = (input && input.value) || "";
  box.inputMode = input && input.numeric ? "numeric" : "text";
  box.maxLength = 30;
  byId("ask-label").textContent = (input && input.label) || "";
}

function setUpSecond(second) {
  byId("ask-both").hidden = !second;
  byId("ask-all").value = second ? second.value : "";
  if (!second) return;
  byId("ask-all-label").textContent = second.label;
  byId("ask-all").maxLength = second.max;
  byId("ask-all").inputMode = second.numeric ? "numeric" : "text";
}

function setUpChoices(choose, time) {
  const isSpeed = choose === "speed";
  const other = byId("ask-days");
  byId("ask-more").hidden = !choose;
  byId("ask-when").hidden = false;
  byId("ask-time-label").textContent = isSpeed ? "Limit" : "Time";
  byId("ask-days-label").textContent = isSpeed ? "How many Mbps" : "How many days";
  other.maxLength = isSpeed ? 4 : 2;
  other.pattern = isSpeed ? "[1-9][0-9]{0,2}|1000" : "[0-9]{1,2}";
  other.title = isSpeed ? "1 to 1000" : "0 to 60";
  if (choose) {
    fill("ask-time", isSpeed ? speedChoices() : timeChoices());
    byId("ask-time").value = time;
  }
  other.value = "";
  choiceChanged();
}

const timeChoices = () => [
  makeOption("1h", `1 hour, until ${clockTime(data.now + HOUR)}`),
  makeOption("0", "Until tonight"),
  ...DAY_CHOICES.map((days) => {
    const lastDay = shortDay(data.midnight + days * DAY - 60);
    return makeOption(days, `${days === 1 ? "1 day" : `${days} days`}, until ${lastDay}`);
  }),
  makeOption("open", "No end date"),
  makeOption("other", "Other"),
];

const speedChoices = () => [
  makeOption("0", "No limit"),
  ...SPEEDS.map((speed) => makeOption(speed, `${speed} Mbps`)),
  makeOption("other", "Other"),
];

// "Other" needs a box to type a number in.
function choiceChanged() {
  const isOther = !byId("ask-more").hidden && byId("ask-time").value === "other";
  byId("ask-other").hidden = !isOther;
  byId("ask-days").disabled = !isOther;
  if (isOther) byId("ask-days").focus();
}

let scrolledTo = 0;

function openDialog() {
  byId("ask").returnValue = "no";
  scrolledTo = window.scrollY;
  // Some phones open a dropdown by themselves, so turn them on after the window is open.
  byId("ask-to").disabled = byId("ask-time").disabled = true;
  byId("ask").showModal();
  byId("ask-to").disabled = byId("ask-time").disabled = false;
  fitDialog();
}

// If the keyboard leaves too little room, the window itself scrolls.
function fitDialog() {
  const dialog = byId("ask");
  const screen = window.visualViewport;
  if (!dialog.open || !screen) return;
  const keyboard = window.innerHeight - screen.height > 100;
  dialog.style.maxHeight = `${screen.height - 36}px`;
  dialog.style.top = keyboard ? `${screen.offsetTop + 18}px` : "";
  dialog.style.bottom = keyboard ? "auto" : "";
  dialog.style.margin = keyboard ? "0 auto" : "";
}

// Stop the page from scrolling while the window is open.
function keepPageStill(event) {
  const dialog = byId("ask");
  if (!dialog.open || (event.touches && event.touches.length > 1)) return;
  const canScroll = dialog.contains(event.target) && dialog.scrollHeight > dialog.clientHeight;
  if (!canScroll) event.preventDefault();
}

function enterMeansYes(event) {
  if (event.key !== "Enter") return;
  event.preventDefault();
  if (byId("ask").querySelector("form").reportValidity()) byId("ask").close("yes");
}

function startDialog() {
  byId("ask-time").onchange = choiceChanged;
  ["ask-input", "ask-all", "ask-days"].forEach((id) => (byId(id).onkeydown = enterMeansYes));
  ["touchmove", "wheel"].forEach((name) =>
    document.addEventListener(name, keepPageStill, { passive: false }),
  );
  if (!window.visualViewport) return;
  window.visualViewport.addEventListener("resize", fitDialog);
  window.visualViewport.addEventListener("scroll", fitDialog);
}
