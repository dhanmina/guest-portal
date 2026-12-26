// The picture at the top, and light or dark mode.

// Day, night or Christmas, the same as the login page.
function drawSky() {
  const now = new Date();
  const hour = now.getHours();
  const date = (now.getMonth() + 1) * 100 + now.getDate();
  const classes = byId("sky").classList;
  classes.toggle("night", hour >= 18 || hour < 5);
  classes.toggle("dusk", hour === 5 || hour === 17);
  classes.toggle("xmas", date >= 1201 || date <= 106);
}

// The first theme is picked at the top of dash.html, before anything shows.
function drawTheme() {
  const label = theme === "dark" ? "Light mode" : "Dark mode";
  document.documentElement.dataset.theme = theme;
  byId("theme").setAttribute("aria-label", label);
  byId("theme").title = label;
}

function switchTheme() {
  theme = theme === "dark" ? "light" : "dark";
  drawTheme();
  try {
    localStorage.setItem("theme", theme);
  } catch (error) {}
}
