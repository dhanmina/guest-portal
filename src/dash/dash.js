var $ = function (id) {
  return document.getElementById(id);
};
var data,
  wide = {},
  picked = {},
  shown = false,
  more = false,
  timer;
var DAYS = [1, 3, 5, 7];

function el(tag, text, cls) {
  var e = document.createElement(tag);
  if (text) e.textContent = text;
  if (cls) e.className = cls;
  return e;
}

function toast(t, slow) {
  $("toast").textContent = t;
  $("toast").classList.add("on");
  clearTimeout(timer);
  timer = setTimeout(
    function () {
      $("toast").classList.remove("on");
    },
    slow ? 7000 : 3000,
  );
}

function title(g) {
  return g.name || (g.group ? g.group + " device" : "Unknown device");
}

function id(g) {
  return g.mac;
}

function day(t) {
  return new Date(t * 1000).toLocaleDateString("en-US", {
    weekday: "short",
    month: "short",
    day: "numeric",
  });
}

// Midnight counts as the day before, so "until Dec 30" means all of Dec 30.
function open(t) {
  return t > 2147000000;
}

function until(t) {
  return open(t)
    ? "the visit ends"
    : (t - data.midnight) % 86400 && t < data.midnight + 86400
      ? clock(t)
      : t <= data.midnight
        ? "tonight"
        : day(t - 60);
}

function left(t) {
  if (open(t)) return "No end date";
  var s = t - data.now;
  if (s >= 172800) return Math.floor(s / 86400) + " days";
  if (s >= 7200) return Math.floor(s / 3600) + " hours";
  var m = Math.max(1, Math.floor(s / 60));
  return m < 60 ? m + " min" : "1 hour" + (m > 60 ? " " + (m - 60) + " min" : "");
}

function remaining(s) {
  // For example: 5 hours 20 min
  var m = Math.max(1, Math.ceil(s / 60)),
    h = Math.floor(m / 60);
  m = m % 60;
  return [h ? h + (h === 1 ? " hour" : " hours") : "", m ? m + " min" : ""]
    .filter(Boolean)
    .join(" ");
}

function sky() {
  // Day, night or Christmas, the same as the login page.
  var d = new Date(),
    h = d.getHours(),
    md = (d.getMonth() + 1) * 100 + d.getDate(),
    c = $("sky").classList;
  c.toggle("night", h >= 18 || h < 5);
  c.toggle("dusk", h === 5 || h === 17);
  c.toggle("xmas", md >= 1201 || md <= 106);
}

function clock(t) {
  return new Date(t * 1000).toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });
}

function when(t) {
  return (
    (t >= data.midnight - 86400 ? "today" : t >= data.midnight - 172800 ? "yesterday" : day(t)) +
    ", " +
    clock(t)
  );
}

function back() {
  return data.past.some(function (g) {
    return picked[g.mac];
  });
}

function chosen() {
  return data.guests.concat(data.past).filter(function (g) {
    return picked[g.mac];
  });
}

function who() {
  var c = chosen();
  return c.length === 1 ? title(c[0]) : many(c.length);
}

function every(list) {
  return (
    list.length > 0 &&
    list.every(function (g) {
      return picked[g.mac];
    })
  );
}

function pick(list) {
  var off = every(list);
  picked = {};
  if (!off)
    list.forEach(function (g) {
      picked[g.mac] = 1;
    });
  draw();
}

function size(n) {
  return n >= 1e9 ? (n / 1e9).toFixed(1) + " GB" : Math.round(n / 1e6) + " MB";
}

function data_used(g) {
  var t = g.today < 5e5 ? "" : size(g.today) + " today",
    m = g.month - g.today < 5e5 ? "" : size(g.month) + " this month";
  return [t && m ? t + ", " + m : t || m];
}

function many(n) {
  return n === 1 ? "1 device" : n + " devices";
}

function plain(t) {
  return String(t)
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "");
}

function send(action, macs, value, done, extra, quiet) {
  var body = new URLSearchParams(
    Object.assign(
      {
        action: action || "",
        macs: (macs || []).join(","),
        value: value === undefined ? "" : plain(value),
      },
      extra,
    ),
  );
  return fetch(location.pathname, { method: "POST", body: body })
    .then(function (r) {
      return r.json();
    })
    .then(function (d) {
      $("login").hidden = d.need !== "login";
      $("setup").hidden = d.need !== "setup";
      $("main").hidden = !!d.need;
      if (d.need === "reload") {
        send();
        return;
      }
      if (d.need) {
        if (d.error) toast(d.error);
        return;
      }
      data = d;
      draw();
      greet();
      scanned(d);
      if (d.error) toast(d.error);
      else if (done) toast(done + (d.note ? ". " + d.note : ""), d.note);
    })
    .catch(function () {
      if (!quiet) toast("The router did not answer. Check that you are on your own Wi-Fi.");
    });
}

function digits(box, text) {
  box.replaceChildren.apply(
    box,
    text.split("").map(function (c) {
      return el("span", c);
    }),
  );
}

// I scanned a guest's QR, so ask for a name and let them in.
var secret = "";

function readQr() {
  var m = location.hash.match(/^#let=([0-9a-f]+)$/);
  if (m) {
    secret = m[1];
    history.replaceState(null, "", "#guests");
  }
  return !!m;
}

function scanned(d) {
  if (d.asked) letIn(d.asked, d.asked.name);
  else if (secret && !d.error && secret !== "asked") {
    var s = secret;
    secret = "asked";
    send("knocked", [], "", "", { let: s });
    scanned.secret = s;
  }
}

// Remember the last family for 15 minutes, so their next phone needs only one tap.
function lastGroup(id) {
  try {
    if (id !== undefined) {
      localStorage.setItem("group", id + "|" + data.now);
      return "";
    }
    var g = (localStorage.getItem("group") || "").split("|");
    return data.now - g[1] < 900 &&
      data.visits.some(function (v) {
        return v.id === g[0];
      })
      ? g[0]
      : "";
  } catch (e) {
    return "";
  }
}

function letIn(who, name) {
  // Used for a scanned QR, and for devices I ticked.
  var s = scanned.secret,
    to = $("ask-to"),
    box = $("ask-input"),
    was = "",
    many_ = who.picked && who.picked.length > 1;
  var families = data.visits.filter(function (v) {
    return who.picked ? !who.via || who.via !== v.id : !v.one || v.mac !== who.mac;
  });
  ask(
    who.head || "Let this device in?",
    who.text ||
      (who.old ? "It just typed " + who.old + "'s expired code. " : "") +
        (who.host ? who.host + ", " : "") +
        who.mac,
    name,
    who.yes || "Let in",
    function (n, days, o, phone) {
      n = plain(n).trim();
      var how = to.value,
        family = families.filter(function (v) {
          return v.id === how;
        })[0];
      var twin =
        !family &&
        data.visits.some(function (v) {
          return (how === "new" || !v.one) && v.name.toLowerCase() === n.toLowerCase();
        });
      if ((!n && !family) || twin) {
        toast(
          twin
            ? n + " already has a visit. Pick it in Add to, or use another name."
            : how === "new"
              ? "Give the visit a name first."
              : "Give it a name first.",
        );
        letIn(who, how === "new" ? phone : name);
        to.value = how;
        to.onchange();
        return;
      }
      var head = many_ ? many(who.picked.length) : n || (who.picked ? name : "") || "The device",
        macs = who.picked || [];
      picked = {};
      send(
        who.picked ? "move" : "letin",
        macs,
        days,
        family
          ? (how === "new" || many_ ? many(macs.length || 1) : head) + " joined " + family.name
          : n + (how === "new" ? " has a visit" : " is online"),
        { name: n, phone: how === "new" && !many_ ? plain(phone) : "", open: o, let: s, to: how },
      ).then(function () {
        if (data.error) return;
        lastGroup(
          how === "new"
            ? data.visits
                .filter(function (v) {
                  return !v.one && v.name === n;
                })
                .map(function (v) {
                  return v.id;
                })
                .sort()
                .pop() || ""
            : how,
        );
      });
    },
    "text",
    "let",
  );
  to.replaceChildren.apply(
    to,
    (many_ ? [] : [option("", "Just this device")]).concat(
      families.map(function (v) {
        return option(v.id, v.name + ", " + many(v.count));
      }),
      option("new", "New visit, many devices"),
    ),
  );
  $("ask-group").hidden = false;
  to.value = who.picked ? (many_ ? to.options[0].value : "") : lastGroup();
  function warn() {
    // Another online device already has this name.
    var v = to.value
      ? null
      : data.visits.filter(function (v) {
          return (
            v.one &&
            v.mac &&
            v.mac !== who.mac &&
            v.name.toLowerCase() === plain(box.value).trim().toLowerCase() &&
            data.guests.some(function (g) {
              return g.mac === v.mac && g.code === v.code && g.online;
            })
          );
        })[0];
    $("ask-warn").hidden = !v;
    $("ask-warn").textContent = v
      ? v.name +
        " is online on another device, and that one will go offline. To keep both, pick " +
        v.name +
        " in Add to."
      : "";
  }
  to.onchange = function () {
    var family = to.value && to.value !== "new",
      two = to.value === "new" && !many_,
      phone = $("ask-all");
    $("ask-label").textContent = family
      ? many_
        ? ""
        : "Name of this device (optional)"
      : to.value
        ? "Name of the visit"
        : "Name";
    box.hidden = family && many_;
    // A new visit needs its own name, so what I typed becomes the device's name.
    $("ask-both").hidden = !two;
    $("ask-all-label").textContent = "Name of this device (optional)";
    phone.maxLength = 30;
    phone.inputMode = "text";
    if (two && was !== "new") {
      phone.value = box.value;
      box.value = "";
    } else if (!two && was === "new" && !many_) box.value = phone.value;
    was = to.value;
    $("ask-when").hidden = !!family;
    $("ask-other").hidden = !!family || $("ask-time").value !== "other";
    $("ask-days").disabled = $("ask-other").hidden;
    warn();
  };
  box.oninput = warn;
  to.onchange();
}

readQr();

function simple(name, list, action, label, done) {
  $(name + "-box").hidden = !list.length;
  $(name).replaceChildren.apply(
    $(name),
    list.map(function (g) {
      var li = el("li"),
        who = el("div", "", "who"),
        b = el("button", label);
      who.append(el("b", title(g)));
      if (g.wait) {
        var w = el("small");
        w.dataset.end = Date.now() / 1000 + g.wait;
        who.append(w);
      }
      who.append(el("small", id(g)));
      b.onclick = function () {
        send(action, [g.mac], "", title(g) + " " + done);
      };
      li.append(who, b);
      return li;
    }),
  );
}

function wifi() {
  var on = data.wifi === "on",
    t = data.turning === "devices" ? "" : data.turning;
  $("wifi").hidden = !data.wifi;
  $("wifi-do").disabled = !!data.turning;
  $("wifi-title").textContent = t ? "Turning @WIFI@ " + t : "@WIFI@ is " + data.wifi;
  $("home-off").hidden = data.wifi !== "off" || !!t;
  $("wifi-do").textContent = t ? "Wait" : on ? "Turn off" : "Turn on";
  $("wifi-do").className = on || t ? "" : "main";
  $("wifi-note").textContent = t
    ? "This can take a minute. Your other Wi-Fi may drop for a moment."
    : on
      ? "Visitors join with a code"
      : "Codes and visits are kept";
  var v = data.speed.split("|");
  $("speed").hidden = !v[1];
  $("speed-now").textContent = v[0]
    ? v[0] + " Mbps each, " + v[1] + " in total"
    : v[1] + " Mbps, shared by everyone";
  $("wifi-failed").hidden = !data.failed || data.failed === "devices" || !!t;
  $("wifi-failed").textContent = "Turning it " + data.failed + " did not work, so it was put back.";
}

function devices() {
  var busy = !!data.turning;
  $("saving").hidden = data.turning !== "devices";
  $("device-failed").hidden = data.failed !== "devices" || busy;
  $("nets").replaceChildren.apply(
    $("nets"),
    data.nets.map(function (n) {
      var s = el("section"),
        h = el("div", "", "head"),
        add = el("button", "Add device", "link"),
        ul = el("ul");
      h.append(el("h2", n.name + (n.locked ? " (" + n.devices.length + ")" : "")));
      if (n.locked) h.append(add);
      add.disabled = busy;
      add.onclick = function () {
        ask(
          "Add a device to " + n.name,
          "On the new device, open Settings, Wi-Fi, then the details of " +
            n.name +
            ". Copy its Wi-Fi address. Each Wi-Fi network has its own, so use the one shown there.",
          "",
          "Add",
          function (name, _, __, mac) {
            var m = mac.toLowerCase().replace(/[^0-9a-f]/g, "");
            if (m.length !== 12) {
              toast("That is not a Wi-Fi address. It looks like 1a:2b:3c:4d:5e:6f.", 1);
              return;
            }
            send("adddevice", [m.match(/../g).join(":")], "", "Adding " + plain(name), {
              net: n.id,
              name: plain(name),
            });
          },
          "text",
          "",
          { label: "Wi-Fi address", first: "Name", value: "", max: 24, mode: "text" },
        );
      };
      ul.replaceChildren.apply(
        ul,
        n.devices.map(function (d) {
          var li = el("li"),
            who = el("div", "", "who"),
            row = el("div", "", "row"),
            name = d.name || "Unknown device",
            a = el("button", "Rename"),
            b = el("button", "Remove"),
            c = el("button", "Speed");
          who.append(
            el("b", name),
            el(
              "small",
              (d.me ? "This device" : d.online ? "Connected" : "Disconnected") +
                (d.limit ? ", " + d.limit + " Mbps limit" : ""),
            ),
            el("small", id(d)),
          );
          c.onclick = function () {
            ask(
              "Speed for " + name,
              "The most it can use, for downloads and for uploads.",
              null,
              "Save",
              function (_, v) {
                send(
                  "limit",
                  [d.mac],
                  v,
                  +v ? name + " can use " + +v + " Mbps" : "No limit for " + name,
                  { net: n.id },
                );
              },
              "",
              "speed",
            );
            setSpeed(d.limit);
          };
          a.onclick = function () {
            ask("Name this device", "For example, Old phone.", d.name, "Save", function (v) {
              send("namedevice", [d.mac], "", "Name saved", { net: n.id, name: plain(v) });
            });
          };
          b.onclick = function () {
            ask(
              "Remove " + name + "?",
              "It can no longer join " + n.name + ", even with the password.",
              null,
              "Remove",
              function () {
                send("dropdevice", [d.mac], "", "Removing " + name, { net: n.id });
              },
            );
          };
          b.disabled = busy;
          row.append(a);
          row.append(c);
          row.append(b);
          if (d.me || n.devices.length === 1) b.style.visibility = "hidden"; // Hide it but keep the space, so the buttons stay lined up.
          li.append(who, row);
          return li;
        }),
      );
      s.append(
        h,
        el(
          "p",
          n.locked
            ? "Only these devices can join."
            : "Not locked. Anyone with the password can join.",
          "note",
        ),
      );
      if (n.locked) s.append(ul);
      return s;
    }),
  );
}

function group(names) {
  // For example: Miller family device x2
  var n = {};
  names.forEach(function (x) {
    n[x] = (n[x] || 0) + 1;
  });
  return Object.keys(n)
    .map(function (x) {
      return n[x] > 1 ? x + " x" + n[x] : x;
    })
    .join(", ");
}

function air() {
  var total = 0,
    order = { main: 1, open: 2, guest: 3 };
  var nets = data.air.slice().sort(function (a, b) {
    return (order[a.id] || 4) - (order[b.id] || 4);
  });
  $("air").replaceChildren.apply(
    $("air"),
    nets.map(function (n) {
      var names,
        wait = 0;
      if (n.id === "guest") {
        var inside = data.guests.filter(function (g) {
          return n.on.some(function (x) {
            return x.mac === g.mac;
          });
        });
        names = inside.map(title);
        wait = n.on.length - inside.length;
      } else
        names = n.on.map(function (x) {
          return x.name || "Unknown device";
        });
      total += names.length;
      var li = el("li"),
        who = el("div", "", "who");
      who.append(
        el("b", n.name),
        el("small", group(names) || (wait ? "Nobody signed in" : "Nobody")),
      );
      if (wait) who.append(el("small", many(wait) + " without a code yet"));
      li.append(who);
      return li;
    }),
  );
  $("air-count").textContent = "Connected (" + total + ")";
}

function tab() {
  var t = location.hash.slice(1);
  if (t !== "guests" && t !== "devices") t = "home";
  ["home", "guests", "devices"].forEach(function (x) {
    $("tab-" + x).hidden = x !== t;
  });
  $("waiting-box").hidden = !data.waiting.length || t === "devices";
  $("waiting-count").textContent = "Waiting (" + data.waiting.length + ")";
  $("waiting").replaceChildren.apply(
    $("waiting"),
    data.waiting.map(function (w) {
      // Guests who are showing a QR now.
      var li = el("li"),
        who = el("div", "", "who"),
        b = el("button", "Let in");
      who.append(el("b", "Number " + w.number));
      if (w.name) who.append(el("small", w.name));
      who.append(el("small", w.mac));
      b.onclick = function () {
        secret = w.let;
        scanned({});
      };
      li.append(who, b);
      return li;
    }),
  );
  document.querySelectorAll("[data-tab]").forEach(function (b) {
    if (b.dataset.tab === t) b.setAttribute("aria-current", "page");
    else b.removeAttribute("aria-current");
  });
}

function draw() {
  wifi();
  air();
  devices();
  tab();
  $("demo").hidden = !data.demo;
  digits($("code"), data.code);
  $("code-left").textContent = remaining(data.midnight - data.now) + " left";
  $("master").textContent = !data.master
    ? "Not set yet"
    : (shown ? data.master : "******") + ", 7 days";
  document.querySelector("[data-do=show]").hidden = !data.master;
  $("set-master").textContent = data.master ? "Change" : "Set a code";
  $("paused").hidden = !data.paused;
  $("logout").hidden = !!data.demo;
  document.querySelector("[data-do=show]").textContent = shown ? "Hide" : "Show";
  var g = data.guests.slice().sort(function (a, b) {
    return b.online - a.online || b.joined - a.joined;
  });
  Object.keys(picked).forEach(function (m) {
    if (
      !g.concat(data.past).some(function (x) {
        return x.mac === m;
      })
    )
      delete picked[m];
  });
  $("count").textContent = (g.length === 1 ? "Guest (" : "Guests (") + g.length + ")";
  function row(x, lines, side, name) {
    var li = el("li"),
      l = el("label"),
      c = el("input"),
      who = el("div", "", "who"),
      t = el("div", "", "name");
    c.type = "checkbox";
    c.checked = !!picked[x.mac];
    c.onchange = function () {
      // Guests and past guests have different buttons, so only tick from one list.
      var past = data.past.indexOf(x) >= 0;
      if (c.checked) {
        if (past !== back()) picked = {};
        picked[x.mac] = 1;
      } else delete picked[x.mac];
      draw();
      var on = document.querySelectorAll("li label input:checked"),
        low =
          on.length === 1
            ? on[0].closest("li").getBoundingClientRect().bottom +
              $("bar").offsetHeight -
              window.innerHeight
            : 0;
      if (low > 0) window.scrollBy({ top: low, behavior: "smooth" }); // Scroll a little, so the panel does not cover it.
    };
    t.append(el("b", name || title(x)), el("span", side));
    who.append(t);
    lines.forEach(function (n) {
      if (n) who.append(el("small", n));
    });
    l.append(c, who);
    li.append(l);
    return li;
  }
  $("used").hidden = data.used < 5e5;
  $("used").textContent = "All guests used " + size(data.used) + " today.";
  // One card for each visit. It starts closed when it has more than 3 devices.
  function card(key, head, list, make, buttons) {
    var ticked = list.some(function (x) {
        return picked[x.mac];
      }),
      shows = ticked || (key in wide ? wide[key] : list.length <= 3),
      rows = shows ? list.map(make) : [];
    var ul = el("ul", "", "card" + (list.length ? "" : " no-one")),
      li = el("li", "", "card-head");
    li.append(head);
    ul.append(li);
    if (list.length) {
      if (list.length > 3 || !shows)
        head.firstChild.append(
          el(
            "small",
            many(list.length) +
              ", " +
              list.filter(function (x) {
                return x.online;
              }).length +
              " connected",
          ),
        );
      head.querySelector("b").append(el("i", "", "arrow"));
      li.classList.toggle("open", shows);
      head.tabIndex = 0;
      head.setAttribute("role", "button");
      head.setAttribute("aria-expanded", shows);
      head.dataset.key = key;
      li.onclick = function () {
        if (ticked) return;
        wide[key] = !shows;
        draw();
      };
      head.onkeydown = function (e) {
        if (e.key !== "Enter" && e.key !== " ") return;
        e.preventDefault();
        li.onclick();
        document.querySelector('[data-key="' + key + '"]').focus();
      };
    }
    if (buttons) {
      li = el("li", "", "card-acts");
      li.append(buttons);
      ul.append(li);
    }
    rows.forEach(function (x) {
      ul.append(x);
    });
    return ul;
  }
  function heading(name, code, lines) {
    var top = el("div", "", "top"),
      who = el("div", "", "who");
    who.append(el("b", name));
    lines.forEach(function (n) {
      if (n) who.append(el("small", n));
    });
    top.append(who);
    if (code) top.append(el("span", code, "pass"));
    return top;
  }
  function guest(x, v, note) {
    // Only show the end date if it is not the same as the visit's.
    var same = v && v.ends === x.ends;
    return row(
      x,
      [
        (x.online ? "Connected" : "Disconnected") +
          (same || open(x.ends) ? "" : ", until " + until(x.ends)),
        note,
      ].concat(data_used(x), id(x)),
      same ? "" : left(x.ends),
      !v ? "" : !x.name ? "Unnamed device" : x.name === v.name ? "Their device" : "",
    );
  }
  var ids = data.visits.map(function (v) {
      return v.id;
    }),
    cards = data.visits.map(function (v) {
      var row = el("div", "", "row");
      [
        [
          "Copy",
          function () {
            copy(v.code);
          },
        ],
        [
          "Time",
          function () {
            ask(
              "How long is " + v.name + " staying?",
              v.one || v.count === 1
                ? "This changes it for their device."
                : "This changes it for all their devices.",
              null,
              "Save",
              function (_, n, o) {
                send("visitdays", [], n, v.name + " is updated", { id: v.id, open: o });
              },
              "",
              open(v.ends) ? "open" : "days",
            );
          },
        ],
        [
          "Rename",
          function () {
            ask("Rename " + v.name, "The code stays the same.", v.name, "Save", function (n) {
              send("visitname", [], "", plain(n) + " is the new name", {
                id: v.id,
                name: plain(n),
              });
            });
          },
        ],
        [
          "End",
          function () {
            ask(
              "End " + v.name + "?",
              "The code stops working" +
                (v.count ? " and " + many(v.count) + " will be signed out." : "."),
              null,
              "End visit",
              function () {
                picked = {};
                send("endvisit", [], "", v.name + " has ended", { id: v.id });
              },
            );
          },
        ],
      ].forEach(function (x) {
        var b = el("button", x[0]);
        b.onclick = x[1];
        row.append(b);
      });
      return card(
        v.id,
        heading(v.name, v.code, [
          "From " +
            day(+v.id.slice(1)).split(", ")[1] +
            (open(v.ends) ? ", no end date" : " until " + until(v.ends)),
          v.one
            ? v.count
              ? "One device at a time"
              : v.mac
                ? "One device, not on now"
                : "One device, not used yet"
            : v.count
              ? ""
              : "No devices now",
        ]),
        g.filter(function (x) {
          return x.via === v.id;
        }),
        function (x) {
          return guest(x, v, "");
        },
        row,
      );
    });
  [
    ["Daily code", "daily"],
    ["Master code", "master"],
    ["Let in by you", "you"],
    ["Visit has ended", ""],
  ].forEach(function (k) {
    var some = g.filter(function (x) {
      return k[1] ? x.via === k[1] : x.via.charAt(0) === "v" && ids.indexOf(x.via) < 0;
    });
    if (some.length)
      cards.push(
        card(
          k[1] || "ended",
          heading(k[0], k[1] === "daily" ? data.code : "", []),
          some,
          function (x) {
            return guest(
              x,
              null,
              k[1] === "daily" && x.code && x.code !== data.code ? "Older code " + x.code : "",
            );
          },
        ),
      );
  });
  if (!cards.length) {
    var none = el("ul");
    none.append(
      el("li", "Nobody is signed in. New visit makes one code for a whole family.", "nobody"),
    );
    cards.push(none);
  }
  $("guests").replaceChildren.apply($("guests"), cards);
  var p = data.past.sort(function (a, b) {
    return Math.max(b.out, b.last) - Math.max(a.out, a.last);
  });
  $("past-box").hidden = !p.length;
  $("past-count").textContent =
    (p.length === 1 ? "Past guest (" : "Past guests (") + p.length + ")";
  $("more").hidden = p.length <= 5;
  $("more").textContent = more ? "Show fewer" : "Show all";
  $("past").replaceChildren.apply(
    $("past"),
    (more ? p : p.slice(0, 5)).map(function (x) {
      return row(
        x,
        ["Signed out " + when(Math.max(x.out, x.last))].concat(data_used(x), id(x)),
        x.visits === 1 ? "Joined once" : "Joined " + x.visits + " times",
      );
    }),
  );
  simple("locked", data.locked, "tries", "Give tries back", "can try again");
  countdown();
  simple("blocked", data.blocked, "unblock", "Unblock", "is unblocked");
  bar();
}

function option(value, text) {
  var o = el("option", text);
  o.value = value;
  return o;
}

function times() {
  // The choices for how long someone can stay.
  return [
    option("1h", "1 hour, until " + clock(data.now + 3600)),
    option("0", "Until tonight"),
  ].concat(
    DAYS.map(function (n) {
      return option(
        n,
        (n === 1 ? "1 day" : n + " days") + ", until " + day(data.midnight + n * 86400 - 60),
      );
    }),
  );
}

var SPEEDS = [5, 10, 20, 50];

function setSpeed(now) {
  // The choices for speed.
  $("ask-time").value = !now ? "0" : SPEEDS.indexOf(now) < 0 ? "other" : now;
  $("ask-days").value = SPEEDS.indexOf(now) < 0 && now ? now : "";
  $("ask-time").onchange();
}

var held = null;

function picking(on) {
  // Show or hide the rest without moving the list under your finger.
  if (document.body.classList.contains("picking") === on) return;
  var list = $(
      on
        ? back()
          ? "past"
          : "guests"
        : document.body.classList.contains("in-past")
          ? "past"
          : "guests",
    ),
    top = list.getBoundingClientRect().top,
    y = window.scrollY;
  document.body.classList.toggle("picking", on);
  document.body.classList.toggle("in-guests", on && !back());
  document.body.classList.toggle("in-past", on && back());
  if (!on && held && held.now === y) window.scrollTo(0, held.was);
  else window.scrollBy(0, list.getBoundingClientRect().top - top);
  held = on ? { was: y, now: window.scrollY } : null;
}

function bar() {
  var c = chosen();
  $("bar").hidden = !c.length;
  picking(!!c.length);
  document.querySelector("[data-do=all]").hidden = !data.guests.length;
  document.querySelector("[data-do=newvisit]").hidden = !!c.length;
  document.querySelector("[data-do=all]").textContent = every(data.guests)
    ? "Deselect all"
    : "Select all";
  document.querySelector("[data-do=allpast]").textContent = every(data.past)
    ? "Deselect all"
    : "Select all";
  if (!c.length) return;
  $("picked").textContent = c.length === 1 ? title(c[0]) : many(c.length);
  var old = back(),
    visit = data.visits.filter(function (v) {
      return c.some(function (x) {
        return x.via === v.id;
      });
    })[0];
  $("move").textContent = old ? "Let in" : "Move";
  $("picked-more").textContent =
    c.length > 1
      ? c.map(title).join(", ")
      : old
        ? "Signed out " + when(Math.max(c[0].out, c[0].last))
        : visit
          ? "Stays as long as " + visit.name
          : open(c[0].ends)
            ? "No end date"
            : "Until " + until(c[0].ends) + ", " + left(c[0].ends) + " left";
  document.querySelector("[data-do=signout]").hidden = old;
  document.querySelector("[data-do=forget]").hidden = !old;
  document.querySelector("[data-do=rename]").hidden = c.length !== 1;
}

function macs() {
  return chosen().map(function (g) {
    return g.mac;
  });
}

function ask(head, text, value, yes, done, mode, two, all) {
  $("ask-group").hidden = true;
  $("ask-warn").hidden = true;
  $("ask-when").hidden = false;
  $("ask-input").oninput = null;
  $("ask-title").textContent = head;
  $("ask-text").textContent = text;
  $("ask-yes").textContent = yes;
  var i = $("ask-input");
  i.hidden = value === null;
  i.value = value || "";
  i.inputMode = mode || "text";
  i.maxLength = 30;
  $("ask-more").hidden = !two;
  $("ask-label").textContent = all ? all.first : two && value !== null ? "Name" : "";
  $("ask-both").hidden = !all;
  $("ask-all").value = all ? all.value : "";
  if (all) {
    $("ask-all-label").textContent = all.label;
    $("ask-all").maxLength = all.max;
    $("ask-all").inputMode = all.mode;
  }
  $("ask-time-label").textContent = two === "speed" ? "Limit" : "Time";
  $("ask-days-label").textContent = two === "speed" ? "How many Mbps" : "How many days";
  $("ask-days").maxLength = two === "speed" ? 4 : 2;
  $("ask-days").pattern = two === "speed" ? "[1-9][0-9]{0,2}|1000" : "[0-9]{1,2}";
  $("ask-days").title = two === "speed" ? "1 to 1000" : "0 to 60";
  if (two === "speed")
    $("ask-time").replaceChildren.apply(
      $("ask-time"),
      [option("0", "No limit")].concat(
        SPEEDS.map(function (n) {
          return option(n, n + " Mbps");
        }),
        option("other", "Other"),
      ),
    );
  else if (two) {
    $("ask-time").replaceChildren.apply(
      $("ask-time"),
      times().concat(option("open", "No end date"), option("other", "Other")),
    );
    $("ask-time").value = two === "open" ? "open" : two === "let" ? "0" : "5";
  }
  $("ask-days").value = "";
  $("ask-one-box").hidden = two !== "new";
  $("ask-one").checked = false;
  $("ask-time").onchange();
  $("ask").onclose = function () {
    window.scrollTo(0, askedAt);
    if ($("ask").returnValue === "yes")
      done(
        i.value.trim(),
        $("ask-time").value === "other" ? $("ask-days").value.trim() : $("ask-time").value,
        $("ask-time").value === "open" ? "1" : "",
        $("ask-all").value.trim(),
        two === "new" && $("ask-one").checked ? "1" : "",
      );
  };
  $("ask").returnValue = "no";
  askedAt = window.scrollY;
  $("ask-to").disabled = $("ask-time").disabled = true;
  $("ask").showModal();
  $("ask-to").disabled = $("ask-time").disabled = false; // Some phones open the dropdown by themselves, so turn it on a moment later.
  fitAsk();
}

// Stop the page from scrolling while a window is open.
var askedAt = 0,
  seen = window.visualViewport;

function fitAsk() {
  var a = $("ask");
  if (!a.open || !seen) return;
  var keys = window.innerHeight - seen.height > 100;
  a.style.maxHeight = seen.height - 36 + "px";
  a.style.top = keys ? seen.offsetTop + 18 + "px" : "";
  a.style.bottom = keys ? "auto" : "";
  a.style.margin = keys ? "0 auto" : "";
}

if (seen) {
  seen.addEventListener("resize", fitAsk);
  seen.addEventListener("scroll", fitAsk);
}

["touchmove", "wheel"].forEach(function (x) {
  document.addEventListener(
    x,
    function (e) {
      var a = $("ask");
      if (!a.open || (e.touches && e.touches.length > 1)) return;
      if (!a.contains(e.target) || a.scrollHeight <= a.clientHeight) e.preventDefault();
    },
    { passive: false },
  );
});
$("ask-time").onchange = function () {
  var o = !$("ask-more").hidden && this.value === "other";
  $("ask-other").hidden = !o;
  $("ask-days").disabled = !o;
  if (o) $("ask-days").focus();
};
$("ask-input").onkeydown =
  $("ask-all").onkeydown =
  $("ask-days").onkeydown =
    function (e) {
      if (e.key === "Enter") {
        e.preventDefault();
        if ($("ask").querySelector("form").reportValidity()) $("ask").close("yes");
      }
    };

function copy(code) {
  // The normal copy button needs https, so copy the old way.
  var t = el("textarea");
  t.value = code;
  t.style.position = "fixed";
  t.style.opacity = 0;
  document.body.append(t);
  t.select();
  var ok = document.execCommand("copy");
  t.remove();
  toast(ok ? "Copied " + code : "Could not copy. The code is " + code);
}

var DO = {
  wifi: function () {
    if (data.wifi !== "on") {
      send("wifi", [], "on");
      return;
    }
    ask(
      "Turn off @WIFI@?",
      "Nobody can see it anymore, and everyone on it goes offline. Codes and visits are kept.",
      null,
      "Turn off",
      function () {
        send("wifi", [], "off");
      },
    );
  },
  speed: function () {
    var v = data.speed.split("|");
    ask(
      "Speed limits in Mbps",
      "Each device gets up to the first number. All guests together never go over the second.",
      v[0] || "8",
      "Save",
      function (each, _, __, all) {
        send("speed", [], each, "Speed limits are saved", { all: all });
      },
      "numeric",
      "",
      {
        first: "Each device",
        label: "Everyone together",
        value: v[0] ? v[1] : "30",
        max: 3,
        mode: "numeric",
      },
    );
  },
  theme: function () {
    theme = theme === "dark" ? "light" : "dark";
    paint();
    try {
      localStorage.setItem("theme", theme);
    } catch (e) {}
  },
  copy: function () {
    copy(data.code);
  },
  newvisit: function () {
    ask(
      "New visit",
      "A group shares one code. For one person, tick One device at a time.",
      "",
      "Make a code",
      function (n, d, o, _, one) {
        send("newvisit", [], d, plain(n) + " has a code", { name: plain(n), open: o, one: one });
      },
      "text",
      "new",
    );
  },
  newcode: function () {
    ask(
      "Make a new daily code?",
      "The old one stops working. Guests who are already signed in stay online.",
      null,
      "New code",
      function () {
        send("newcode", [], "", "New daily code is ready");
      },
    );
  },
  show: function () {
    shown = !shown;
    draw();
  },
  master: function () {
    ask(
      "New master code",
      "6 digits. Devices already using it stay signed in.",
      "",
      "Save",
      function (v) {
        send("master", [], v, "Master code changed");
      },
      "numeric",
    );
  },
  more: function () {
    more = !more;
    draw();
  },
  all: function () {
    pick(data.guests);
  },
  // Open the full list first, so you can see everything you tick.
  allpast: function () {
    more = true;
    pick(data.past);
  },
  none: function () {
    picked = {};
    draw();
  },
  move: function () {
    // Only a visit can have its own end date, so turn it into one.
    var c = chosen(),
      old = back(),
      one = c.length === 1,
      same = c.every(function (x) {
        return x.via === c[0].via;
      });
    letIn(
      {
        picked: macs(),
        mac: one ? c[0].mac : "",
        via: same && !old ? c[0].via : "",
        head: old ? (one ? "Let this device in?" : "Let these devices in?") : "Move to a visit?",
        yes: old ? "Let in" : "Move",
        text: one ? title(c[0]) : many(c.length),
      },
      one ? c[0].name || "" : "",
    );
  },
  rename: function () {
    var g = chosen()[0];
    ask("Name this device", "For example, Anna iPhone.", g.name, "Save", function (v) {
      picked = {};
      send("name", [g.mac], v, "Name saved");
    });
  },
  signout: function () {
    var m = macs();
    var w = who();
    ask(
      "Sign out " + w + "?",
      "They will need a code to get back online.",
      null,
      "Sign out",
      function () {
        picked = {};
        send("signout", m, "", "Signed out " + w + ". The login page shows in a few seconds.");
      },
    );
  },
  forget: function () {
    var m = macs(),
      w = who();
    ask(
      "Remove " + w + "?",
      "This deletes the name and visits. They can still join again with a code.",
      null,
      "Remove",
      function () {
        picked = {};
        send("forget", m, "", "Removed " + w);
      },
    );
  },
  block: function () {
    var m = macs();
    var w = who();
    ask(
      "Block " + w + "?",
      "They cannot get online until you unblock them. If they used the daily code, it changes too. Visit codes stay the same, and everyone else stays online.",
      null,
      "Block",
      function () {
        picked = {};
        send("block", m, "", "Blocked " + w);
      },
    );
  },
  unpause: function () {
    send("alltries", [], "", "Everyone has their tries back");
  },
  logout: function () {
    data = null;
    send("logout");
  },
  demo: function () {
    picked = {};
    send("demo", [], "", "Made-up guests are back");
  },
};
$("login").onsubmit = function () {
  // Send the password as numbers, so special characters are not lost.
  var hex = Array.from(new TextEncoder().encode($("pw").value))
    .map(function (b) {
      return b.toString(16).padStart(2, "0");
    })
    .join("");
  $("pw").value = "";
  fetch(location.pathname, {
    method: "POST",
    body: new URLSearchParams({ action: "login", pw: hex }),
  })
    .then(function (r) {
      return r.json();
    })
    .then(function (d) {
      if (d.need === "reload") send();
      else toast(d.error);
    });
  return false;
};
window.addEventListener("hashchange", function () {
  picked = {};
  if (readQr()) {
    send();
    return;
  }
  if (data) draw();
});
document.addEventListener("click", function (e) {
  var t = e.target.closest("[data-tab]");
  if (t) {
    history.replaceState(null, "", "#" + t.dataset.tab);
    picked = {};
    draw();
    window.scrollTo(0, 0);
    return;
  }
  var b = e.target.closest("[data-do]");
  if (b) DO[b.dataset.do]();
});
send();
sky();
setInterval(sky, 60000);

function paint() {
  document.documentElement.dataset.theme = theme;
  $("theme").setAttribute("aria-label", theme === "dark" ? "Light mode" : "Dark mode");
  $("theme").title = $("theme").getAttribute("aria-label");
}

paint();

function countdown() {
  // Count down the waiting time.
  document.querySelectorAll("[data-end]").forEach(function (e) {
    var s = Math.ceil(e.dataset.end - Date.now() / 1000);
    e.textContent =
      s <= 0
        ? "Can try again now"
        : "Try again in " +
          (s >= data.lock
            ? Math.round(data.lock / 60) + " min"
            : Math.floor(s / 60) + " min " + (s % 60) + " sec");
  });
}

setInterval(countdown, 1000);
var beat = 0,
  mark = "";

function busy() {
  return !data || document.hidden || $("ask").open || (!data.turning && chosen().length);
}

function peek() {
  // Ask if anything changed first. Load everything only when it did.
  fetch(location.pathname, { method: "POST", body: new URLSearchParams({ action: "peek" }) })
    .then(function (r) {
      return r.json();
    })
    .then(function (d) {
      if (busy()) return;
      if (d.need) {
        send("", [], "", "", null, true);
        return;
      }
      if (d.mark !== mark) {
        mark = d.mark;
        send("", [], "", "", null, true);
      }
    })
    .catch(function () {});
}

setInterval(function () {
  // Check every 2 seconds, and load everything every 20.
  beat++;
  if (busy()) return;
  if (data.turning ? beat % 2 : beat % 10 === 0) send("", [], "", "", null, !!data.turning);
  else if (!data.turning) peek();
}, 2000);
document.addEventListener("visibilitychange", function () {
  if (!busy()) send("", [], "", "", null, true);
});

// The robot at the top. He walks, looks around, jumps and sleeps.
var bot = $("bot"),
  at = 0,
  plan = [],
  next,
  lastly = "",
  met;

function off() {
  return data && data.wifi === "off";
}

function play() {
  if (!plan.length) plan = idea();
  var step = plan.shift();
  if (step.to !== undefined) {
    var far = Math.abs(step.to - at),
      ms = Math.max(1, far * 26);
    bot.className = "walk" + (step.to < at ? " left" : "");
    bot.style.transition = "transform " + ms + "ms steps(" + Math.max(1, Math.round(far / 3)) + ")";
    bot.style.setProperty("--x", step.to + "px");
    at = step.to;
    next = setTimeout(play, ms);
  } else {
    bot.className = step.pose;
    next = setTimeout(play, step.ms);
  }
}

function idea() {
  var far = parseFloat(getComputedStyle(bot).getPropertyValue("--far")) || -96,
    night = $("sky").classList.contains("night"),
    r,
    pick;
  if (off()) return [{ pose: "nap", ms: 4000 }]; // The guest Wi-Fi is off, so he sleeps.
  do {
    r = Math.random();
    pick =
      r < (night ? 0.16 : 0.06)
        ? "nap"
        : r < 0.26
          ? "hop"
          : r < 0.42
            ? "look"
            : r < 0.52
              ? "wait"
              : "walk";
  } while (pick !== "walk" && lastly !== "walk");
  lastly = pick;
  if (pick === "nap")
    return [
      { pose: "nap", ms: 12000 },
      { pose: "", ms: 1000 },
    ];
  if (pick === "hop") return [{ pose: "hop", ms: 1500 }];
  if (pick === "look")
    return [
      { pose: "side left", ms: 900 },
      { pose: "side", ms: 900 },
      { pose: "side left", ms: 600 },
      { pose: "", ms: 1200 },
    ];
  if (pick === "wait") return [{ pose: "", ms: 3000 }];
  do {
    r = Math.round((Math.random() * far) / 3) * 3;
  } while (Math.abs(r - at) < Math.min(30, -far / 4));
  return [{ to: r }, { pose: r < at ? "side left" : "side", ms: 500 }];
}

function party() {
  if (bot.classList.contains("party")) return;
  var now = new DOMMatrix(getComputedStyle(bot).transform).m41; // Stop where he is, even in the middle of a walk.
  clearTimeout(next);
  bot.style.transition = "none";
  bot.style.setProperty("--x", now + "px");
  at = now;
  bot.className = "hop party";
  plan = [];
  lastly = "hop";
  next = setTimeout(play, 1900);
}

function greet() {
  var macs = data.guests.map(function (g) {
    return g.mac;
  });
  if (
    met &&
    macs.some(function (m) {
      return met.indexOf(m) < 0;
    })
  )
    party();
  met = macs;
}

if (!matchMedia("(prefers-reduced-motion: reduce)").matches) {
  bot.onclick = party;
  next = setTimeout(play, 1500);
}
