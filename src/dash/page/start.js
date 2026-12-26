// Draws the page, and starts everything.
function draw() {
  forgetGoneTicks();
  drawTabs();
  drawWaiting();
  drawHome();
  drawSettings();
  drawGuests();
  drawDevices();
  drawPanel();
}

document.addEventListener("click", (event) => {
  const tab = event.target.closest("[data-tab]");
  if (tab) {
    openTab(tab.dataset.tab);
    return;
  }
  const clicked = event.target.closest("[data-do]");
  if (clicked) ACTIONS[clicked.dataset.do]();
});

window.addEventListener("hashchange", () => {
  ticked = {};
  if (readScannedQr()) refresh();
  else if (data) draw();
});

document.addEventListener("visibilitychange", () => {
  if (!isBusy()) refresh(true);
});

byId("login").onsubmit = signIn;
readScannedQr();
startDialog();
startRobot();
drawTheme();
drawSky();
refresh();
setInterval(drawSky, 60000);
setInterval(countDown, 1000);
setInterval(check, 2000);
