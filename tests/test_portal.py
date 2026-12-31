"""Tests for the guest portal. They use an empty folder and a pretend Telegram."""

import hashlib, json, os, re, shutil, subprocess, tempfile, time, unittest, xml.dom.minidom
from pathlib import Path
from telegram import Telegram, TOKEN

HERE = os.path.dirname(os.path.abspath(__file__))
DIST = os.path.join(HERE, "..", "dist")
BUSYBOX = os.environ.get("BUSYBOX") or shutil.which("busybox")
ME = 71234
mac = lambda n: "aa:00:00:00:00:%02d" % n
flat = lambda n: mac(n).replace(":", "")


class Case(unittest.TestCase):
    def setUp(s):
        s.dir = tempfile.mkdtemp()
        s.bin = os.path.join(s.dir, "bin")
        shutil.copytree(os.path.join(HERE, "bin"), s.bin)
        for tool in "awk cat cp cut date flock grep head hexdump mkdir mv rm sed sh sha256sum sleep sort tail tar touch tr uniq wc".split():
            os.symlink(BUSYBOX, os.path.join(s.bin, tool))
        for name in ("guestctl", "guestbot"):
            text = (
                Path(DIST, "router", name).read_text().replace("#!/bin/sh", "#!%s sh" % BUSYBOX, 1)
            )
            s.program(name, text)
        s.env = dict(
            PATH=s.bin + ":/usr/bin:/bin",
            TZ="Asia/Manila",
            GUEST_DIR=s.dir,
            GUEST_SETTINGS=os.path.join(s.dir, "settings"),
            GUEST_BOT=os.path.join(s.bin, "guestbot"),
            TG_WAIT="1",
        )
        s.write("code", "482913\n")
        s.write("code.day", time.strftime("%Y%m%d") + "\n")
        s.now = int(time.time())
        s.midnight = s.now - (s.now + 28800) % 86400 + 86400

    def tearDown(s):
        shutil.rmtree(s.dir, ignore_errors=True)

    def program(s, name, text):
        p = Path(s.bin, name)
        p.write_text(text)
        p.chmod(0o755)

    def write(s, name, text):
        Path(s.dir, name).write_text(text)

    def read(s, name):
        try:
            return Path(s.dir, name).read_text()
        except FileNotFoundError:
            return ""

    def rows(s, name):
        return [l.split("|") for l in s.read(name).splitlines()]

    def ctl(s, *a):
        r = subprocess.run(
            [os.path.join(s.bin, "guestctl"), *a], env=s.env, capture_output=True, text=True
        )
        s.assertEqual(r.stderr, "")
        return r.stdout.strip()

    def bot(s, *a):
        r = subprocess.run(
            [os.path.join(s.bin, "guestbot"), *a], env=s.env, capture_output=True, text=True
        )
        s.assertEqual(r.stderr, "")
        return r.stdout

    def visit(s, name, days="3", one=False):
        return re.search(
            r"<code>(\d{6})",
            s.bot("answer", "%s %s %s" % ("/one" if one else "/visit", name, days)),
        )[1]

    def older(s, name, field, seconds):
        s.write(
            name,
            "".join(
                "|".join(str(int(v) - seconds) if i == field else v for i, v in enumerate(r)) + "\n"
                for r in s.rows(name)
            ),
        )


class SignIn(Case):
    def test_daily_code(s):
        s.assertEqual(s.ctl("look", mac(1)), "enter 5")
        s.assertEqual(s.ctl("try", mac(1), "482913"), "connected 5")
        s.assertEqual(s.rows("guests")[0][1:3], [str(s.midnight), "daily"])
        s.assertEqual(s.ctl("look", mac(1)), "here 5")

    def test_five_tries_then_wait(s):
        s.assertEqual(
            [s.ctl("try", mac(1), "00000%d" % i) for i in range(5)],
            ["wrong 4", "wrong 3", "wrong 2", "wrong 1", "blocked 900"],
        )
        s.assertTrue(s.ctl("try", mac(1), "482913").startswith("blocked"))
        s.older("guest-fails-list", 2, 901)
        s.assertEqual(s.ctl("try", mac(1), "482913"), "connected 5")

    def test_new_devices_queue_after_100_wrong_codes(s):
        os.remove(os.path.join(s.bin, "sleep"))
        s.program("sleep", '#!/bin/sh\necho "$1" >>"$GUEST_DIR/slept"\nexec /bin/sleep 0.3\n')
        s.write("master", "705216\n")
        s.write("guest-fails-list.total", "99\n")
        s.assertEqual(s.ctl("try", mac(1), "000000"), "wrong 4")
        s.assertEqual(s.read("slept"), "")
        start = time.time()
        tries = [
            subprocess.Popen(
                [os.path.join(s.bin, "guestctl"), "try", mac(n), "000000"],
                env=s.env,
                stdout=subprocess.DEVNULL,
            )
            for n in range(2, 6)
        ]
        for one in tries:
            one.wait()
        s.assertGreater(time.time() - start, 1.2)  # One after the other.
        s.assertEqual(s.read("slept"), "5\n" * 4)
        s.assertEqual(s.ctl("try", mac(1), "705216"), "connected 4")  # All codes still work.
        s.assertEqual(s.read("slept"), "5\n" * 5)
        s.assertEqual(s.ctl("try", mac(1), "482913"), "connected 4")  # It was here before.
        s.assertEqual(s.read("slept"), "5\n" * 5)

    def test_code_shows_only_after_joining(s):
        s.ctl("try", mac(1), "482913")
        s.assertEqual(s.ctl("page", mac(1)), "here 5|yes|" + s.ctl("mycode", mac(1)))
        s.older("guests", 3, 901)
        s.assertEqual(s.ctl("page", mac(1)), "here 5|yes|")

    def test_visit_ends_for_everyone_and_code_expires(s):
        c = s.visit("Miller")
        s.ctl("try", mac(1), c)
        s.ctl("try", mac(2), c)
        s.assertEqual(s.ctl("mycode", mac(1)), c + " shared")
        s.write("visits", s.read("visits").replace(str(s.midnight + 3 * 86400), str(s.now - 1)))
        s.older("guests", 1, 4 * 86400)
        s.ctl("tick")
        s.assertEqual(s.rows("guests"), [])
        s.assertEqual(s.ctl("try", mac(1), c), "expired 5")
        s.assertNotEqual(s.visit("Miller"), c)

    def test_visit_beats_daily_code(s):
        c = s.visit("Miller")
        s.ctl("try", mac(1), c)
        s.ctl("try", mac(1), "482913")
        s.assertEqual(s.ctl("mycode", mac(1)), c + " shared")

    def test_one_device_code_moves(s):
        c = s.visit("Beth", one=True)
        s.ctl("try", mac(1), c)
        s.ctl("try", mac(2), c)
        s.assertEqual([g[0] for g in s.rows("guests")], [mac(2)])
        s.ctl("try", mac(1), c)
        s.assertEqual([g[0] for g in s.rows("guests")], [mac(1)])
        s.assertEqual(s.ctl("try", mac(2), c), "taken 5")  # The owner took it back.

    def test_new_day(s):
        s.ctl("try", mac(1), "482913")
        s.write("code.day", "20200101\n")
        s.older("guests", 1, 86400)
        s.ctl("tick")
        s.assertNotEqual(s.ctl("code"), "482913")
        s.assertEqual(s.rows("guests"), [])
        s.assertEqual(s.ctl("try", mac(1), "482913"), "expired 5")

    def test_other_limits(s):
        s.write("settings", "MAX=3\nLOCKOUT=600\n")
        s.assertEqual(
            [s.ctl("try", mac(1), "00000%d" % i) for i in range(3)],
            ["wrong 2", "wrong 1", "blocked 600"],
        )

    def test_lost_code_is_replaced(s):
        for bad in ("", "12\n", "abcdef\n"):
            s.write("code", bad)
            s.ctl("tick")
            s.assertRegex(s.ctl("code"), r"^\d{6}$")

    def test_many_at_once(s):
        run = lambda *a: [
            p.wait()
            for p in [
                subprocess.Popen(
                    [os.path.join(s.bin, "guestctl"), a[0], mac(n), *a[1:]],
                    env=s.env,
                    stdout=subprocess.DEVNULL,
                )
                for n in range(1, 31)
            ]
        ]
        run("try", "482913")
        s.assertEqual(len(s.rows("guests")), 30)
        run("knock")
        s.assertEqual(len({k[3] for k in s.rows("guest-knock")}), 30)

    def test_qr_and_block(s):
        s.assertRegex(s.ctl("knock", mac(1)), r"^[a-f0-9]{12} [1-9]{2}$")
        s.assertEqual(s.ctl("inside", mac(1)), "")
        s.ctl("try", mac(1), "482913")
        s.assertEqual(s.ctl("inside", mac(1)), "in")
        s.write("blocked", mac(1) + "\n")
        s.assertEqual(s.ctl("inside", mac(1)), "no")
        s.assertEqual(s.ctl("look", mac(1)), "banned 0")
        s.assertEqual(s.ctl("knock", mac(1)), "")
        s.assertEqual(s.ctl("try", mac(1), "482913"), "banned 0")
        s.assertEqual(s.ctl("inside", ""), "")


class Page(Case):
    def page(s, query, file="dev"):
        r = subprocess.run(
            [BUSYBOX, "sh", os.path.join(DIST, file)],
            env=dict(s.env, REQUEST_URI="/login", REQUEST_METHOD="GET", QUERY_STRING=query),
            capture_output=True,
            text=True,
        )
        s.assertEqual(r.stderr, "")
        return r.stdout.replace("\r", "").split("\n\n", 1)[1]

    def test_every_screen_is_strict_markup(s):
        for q in "enter back short wrong1 wrong3 wrong4 blocked banned connected here taken expired elsewhere".split():
            for t in ("day&holiday=none", "night&holiday=christmas"):
                d = xml.dom.minidom.parseString(s.page("state=%s&time=%s" % (q, t)))
                s.assertTrue(
                    [p for p in d.getElementsByTagName("p") if p.getAttribute("id") == "text"][
                        0
                    ].firstChild.nodeValue
                )

    def test_rules_for_words(s):
        text = (
            Path(HERE, "../src/messages.sh").read_text()
            + Path(HERE, "../src/page.html").read_text()
        )
        said = " ".join(re.findall(r'"([^"]*)"', text)).lower()
        for never in (
            "today",
            "midnight",
            "first try",
            "tries left",
            "game over",
            "ask someone",
            "show $host_name.",
        ):
            s.assertNotIn(never, said)

    def test_settings_reach_the_page(s):
        s.write(
            "settings",
            "HOST_NAME='Ana'\nHOST_HIM='her'\nWIFI_NAME='Casa Libre'\nMAX=3\nLOCKOUT=600\n",
        )
        p = s.page("state=enter")
        s.assertIn("show it to Ana", p)
        s.assertIn("<h1>Casa Libre</h1>", p)
        s.assertIn(" and show her ", p)
        s.assertNotIn("Guest WiFi", p)
        s.assertIn("full = 600", p)
        s.assertIn("Try again in 10 min", s.page("state=blocked"))

    def test_other_addresses_lead_to_the_page(s):
        r = subprocess.run(
            [BUSYBOX, "sh", os.path.join(DIST, "prod")],
            env=dict(s.env, REQUEST_URI="/hotspot-detect.html", REQUEST_METHOD="GET"),
            capture_output=True,
            text=True,
        )
        s.assertIn("Location: http://192.168.50.1:2080/login", r.stdout)

    def test_nothing_about_one_home_in_the_project(s):
        for f in Path(HERE, "../src").rglob("*"):
            if f.is_file():
                s.assertNotRegex(
                    f.read_text(),
                    r"(?<![\d.])10\.\d+\.\d+\.\d+|\d{9,10}:[\w-]{30,}|/Users/|/home/",
                    str(f),
                )

    def test_no_test_codes_in_the_live_page(s):
        s.assertNotIn("123456", Path(DIST, "prod").read_text())


class Dashboard(Case):
    def setUp(s):
        super().setUp()
        s.env["DASH"] = "1"
        s.key = "a" * 64
        os.mkdir(os.path.join(s.dir, "guest-dash-sessions"))
        s.write("guest-dash-sessions/" + s.key, str(s.now))
        s.write("dash-password", "ab|x")
        for name, text in (
            ("uci", "exit 1"),
            ("iw", ":"),
            ("ip", ":"),
            ("ubus", ":"),
            ("wifi", ":"),
        ):
            s.program(name, "#!/bin/sh\n%s\n" % text)

    def post(s, body, cookie=True, address="192.168.1.50", raw=False):
        r = subprocess.run(
            [BUSYBOX, "sh", os.path.join(DIST, "router", "dashboard")],
            input=body,
            env=dict(
                s.env,
                REQUEST_METHOD="POST",
                CONTENT_LENGTH=str(len(body)),
                REMOTE_ADDR=address,
                HTTP_COOKIE="x=1; guestdash=" + s.key if cookie is True else cookie or "",
            ),
            capture_output=True,
            text=True,
        )
        s.assertEqual(r.stderr, "")
        if raw:
            return r.stdout
        return json.loads(r.stdout.replace("\r", "").split("\n\n", 1)[1])

    def test_guests_never_reach_it(s):
        for address in ("192.168.50.77", "::ffff:192.168.50.77"):
            for body in ("action=", "action=login&pw=00"):
                answer = s.post(body, address=address, raw=True)
                s.assertTrue(answer.startswith("Status: 403"), answer)
                s.assertNotIn("{", answer)

    def test_password_is_saved_again_in_the_slow_way(s):
        word = "blue lamp".encode().hex()
        s.write("dash-password", "ab|" + hashlib.sha256(("ab" + word).encode()).hexdigest() + "\n")
        s.assertEqual(s.post("action=login&pw=00")["error"], "Wrong password.")
        s.assertEqual(s.read("dash-password").count("|"), 1)
        s.assertEqual(s.post("action=login&pw=" + word), {"need": "reload"})
        salt, saved, kind = s.read("dash-password").strip().split("|")
        text = salt + word
        while len(text) < 65536:
            text += text
        s.assertEqual((saved, kind), (hashlib.sha256((text * 128).encode()).hexdigest(), "slow"))
        s.assertEqual(s.post("action=login&pw=" + word), {"need": "reload"})
        s.assertEqual(s.post("action=login&pw=00")["error"], "Wrong password.")

    def test_needs_password(s):
        s.assertEqual(s.post("action=", False), {"need": "login"})
        s.assertEqual(s.post("action=peek", False), {"need": "login"})
        s.assertEqual(s.post("action=login&pw=00")["error"], "Wrong password.")

    def test_only_the_right_cookie_opens_it(s):
        ask = lambda cookie: s.post("action=peek", cookie=cookie)
        for good in ("guestdash=" + s.key, "a=b; guestdash=" + s.key + "; c=d"):
            s.assertIn("mark", ask(good))
        for bad in ("guestdash=" + "b" * 64, "guestdash=" + s.key[1:], "guestdash=../code", "x=1"):
            s.assertEqual(ask(bad), {"need": "login"})
        s.write("guest-dash-sessions/" + s.key, str(s.now - 31 * 86400))
        s.assertEqual(ask("guestdash=" + s.key), {"need": "login"})
        s.assertFalse(os.path.exists(os.path.join(s.dir, "guest-dash-sessions", s.key)))

    def test_a_group_has_one_line_each_in_the_history(s):
        old = s.now - 9000
        s.write("seen", "".join(f"{mac(n)}|{old}|{old}|{old}|2|daily|\n" for n in (1, 2, 3)))
        s.write("guests", f"{mac(4)}|{s.now + 9000}|daily|{old}|482913\n")
        s.post("action=move&to=new&name=Baker&value=1&macs=" + ",".join(map(mac, (1, 3, 4))))
        s.assertEqual(
            [(r[0], r[4], r[6]) for r in s.rows("seen")],
            [
                (mac(1), "3", "Baker"),
                (mac(2), "2", ""),
                (mac(3), "3", "Baker"),
                (mac(4), "1", "Baker"),
            ],
        )

    def test_visit_with_a_difficult_name(s):
        d = s.post("action=newvisit&name=Pat+O%27Neil%3Cb%3E%22&value=05&open=&one=1")
        v = d["visits"][0]
        s.assertEqual((v["name"], v["one"], v["ends"]), ("Pat O'Neilb", 1, s.midnight + 5 * 86400))
        d = s.post("action=visitdays&id=%s&value=2h&open=" % v["id"])
        s.assertLess(abs(d["visits"][0]["ends"] - s.now - 7200), 10)
        s.assertIn(
            "already has a visit", s.post("action=newvisit&name=pat+o'neilb&value=1")["error"]
        )
        s.assertEqual(s.post("action=endvisit&id=" + v["id"])["visits"], [])

    def test_devices(s):
        for n in (1, 2):
            s.ctl("try", mac(n), "482913")
        both = "%2C".join(mac(n).replace(":", "%3A") for n in (1, 2))
        d = s.post("action=name&macs=%s&value=Jun" % mac(1).replace(":", "%3A"))
        s.assertIn("Jun", [g["name"] for g in d["guests"]])
        d = s.post("action=block&macs=" + both)
        s.assertEqual((len(d["guests"]), len(d["blocked"])), (0, 2))
        s.assertNotEqual(d["code"], "482913")
        s.assertEqual(len(s.post("action=unblock&macs=" + both)["blocked"]), 0)

    def test_let_in_by_qr(s):
        secret = s.ctl("knock", mac(3)).split()[0]
        s.assertEqual(s.post("action=knocked&let=" + secret)["asked"]["mac"], mac(3))
        s.assertEqual(
            s.post("action=letin&let=%s&name=&value=1" % secret)["error"],
            "Give the device a name first.",
        )
        d = s.post("action=letin&let=%s&name=Ana&value=1" % secret)
        s.assertEqual(d["guests"][0]["name"], "Ana")
        s.assertEqual(s.ctl("inside", mac(3)), "in")

    def test_mark_changes_only_when_something_does(s):
        a = s.post("action=peek")["mark"]
        s.assertEqual(a, s.post("action=peek")["mark"])
        s.ctl("try", mac(1), "482913")
        s.assertNotEqual(a, s.post("action=peek")["mark"])

    def test_speed_of_a_guest_right_now(s):
        dump = "Station aa:00:00:00:00:02 (on phy0-ap1)\\n\\trx bytes:\\t5000000000\\n\\trx packets:\\t9\\n\\ttx bytes:\\t7000\\n"
        s.program("iw", f"#!/bin/sh\nprintf '{dump}'\n")
        lines = Path(HERE, "../src/dash/state.sh").read_text()
        part = lambda name: re.search(rf"^{name}\(\) {{\n.*?^}}", lines, re.S | re.M)[0]
        script = part("traffic_lines") + "\n" + part("traffic_json")
        script += "\ntraffic() { iw | traffic_lines; }\ntraffic_json"
        out = subprocess.run(
            [BUSYBOX, "sh", "-c", script], env=s.env, capture_output=True, text=True
        )
        s.assertEqual(out.stdout, '"aa:00:00:00:00:02":[7000,5000000000]')
        s.program("iw", "#!/bin/sh\n")
        answer = s.post("action=peek")
        s.assertGreater(answer["at"], 0)
        s.assertEqual(answer["use"], {})

    def test_on_does_not_wake_a_part_i_turned_off(s):
        lines = Path(HERE, "../src/dash/env-prod.sh").read_text()
        script = (
            re.search(r"^switch_parts\(\) {\n.*?^}", lines, re.S | re.M)[0]
            + """
D=$GUEST_DIR
guest_wifi() { cat "$D/parts"; }
uci() {
  case "$1" in
    set) echo "${2#*=}" >"$D/${2%%=*}" ;;
    *) cat "$D/$3" 2>/dev/null ;;
  esac
}
for step in "$@"; do switch_parts "$step"; done
"""
        )

        def state(steps, two, five, parts="wireless.two\nwireless.five\n"):
            s.write("parts", parts)
            s.write("wireless.two.disabled", two + "\n")
            s.write("wireless.five.disabled", five + "\n")
            run = [BUSYBOX, "sh", "-c", script, "sh", *steps]
            s.assertEqual(subprocess.run(run, env=s.env, capture_output=True, text=True).stderr, "")
            return (s.read("wireless.two.disabled") + s.read("wireless.five.disabled")).split()

        s.assertEqual(state(["on"], "1", "1"), ["0", "0"])  # from an older version
        s.assertEqual(state(["off"], "0", "1"), ["1", "1"])
        s.assertEqual(state(["on"], "1", "1"), ["0", "1"])
        s.assertEqual(state(["off", "on"], "0", "0"), ["0", "0"])
        s.assertEqual(state(["off", "on"], "0", "1"), ["0", "1"])
        s.assertEqual(state(["on"], "1", "1", "wireless.new\n"), ["1", "1"])  # another router
        s.assertEqual(s.read("wireless.new.disabled"), "0\n")

    def test_speed_limit_for_my_own_device(s):
        s.program(
            "uci",
            """#!/bin/sh
case "$*" in "show wireless") echo "wireless.w0.network='lan'";; *w0.ssid) echo Home;; *w0.macfilter) echo allow;; *w0.maclist) echo "BA:00:00:00:00:04 BA:00:00:00:00:02";; *network.lan.device) echo br-lan;; *) exit 1;; esac
""",
        )
        ok = '#!/bin/sh\ncase "$1 $2" in "class show") for i in $(seq $(grep -c "|main" $GUEST_DIR/limits)); do echo "class htb 7a:$i"; done;; "filter show") for i in $(seq $(grep -c "|main" $GUEST_DIR/limits)); do echo speed-limit; done;; esac\n'
        s.program("tc", ok)
        os.symlink(BUSYBOX, os.path.join(s.bin, "seq"))
        limit = lambda d: {x["mac"]: x["limit"] for x in d["nets"][0]["devices"]}
        m = "ba:00:00:00:00:04"
        d = s.post("action=limit&net=main&macs=ba%3A00%3A00%3A00%3A00%3A04&value=010")
        s.assertEqual((d["error"], limit(d)), ("", {m: 10, "ba:00:00:00:00:02": 0}))
        s.assertEqual(s.read("limits"), m + "|10|main\n")
        for bad in ("1001", "x", "-5h", "99999"):
            self = s.post("action=limit&net=main&macs=ba%3A00%3A00%3A00%3A00%3A04&value=" + bad)
        s.assertEqual(
            s.post("action=limit&net=main&macs=ba%3A00%3A00%3A00%3A00%3A09&value=5")["error"],
            "Pick 1 to 1000 Mbps.",
        )
        s.assertEqual(
            limit(s.post("action=limit&net=main&macs=ba%3A00%3A00%3A00%3A00%3A04&value=20"))[m], 20
        )
        s.program("tc", "#!/bin/sh\nexit 1\n")
        d = s.post("action=limit&net=main&macs=ba%3A00%3A00%3A00%3A00%3A04&value=5")
        s.assertIn("did not accept", d["error"])
        s.assertEqual(limit(d)[m], 20)  # The old limit is kept.
        s.program("tc", ok)
        s.assertEqual(
            limit(s.post("action=limit&net=main&macs=ba%3A00%3A00%3A00%3A00%3A04&value=0"))[m], 0
        )
        s.assertEqual(s.read("limits"), "")

    def test_unknown_and_long_input(s):
        s.assertEqual(s.post("action=rm")["error"], "Unknown action.")
        s.assertEqual(
            len(s.post("action=newvisit&value=1&name=" + "x" * 300)["visits"][0]["name"]), 30
        )


class Bot(Case):
    def setUp(s):
        super().setUp()
        s.tg = Telegram()
        s.env["TG_API"] = s.tg.url
        s.write("bot", TOKEN + "\n")
        s.write("bot-owner", "%d\n" % ME)
        s.err = open(os.path.join(s.dir, "err"), "w+")
        s.run_ = subprocess.Popen([os.path.join(s.bin, "guestbot"), "run"], env=s.env, stderr=s.err)
        s.keys = []
        s.last = 0

    def tearDown(s):
        s.run_.kill()
        s.run_.wait()
        s.tg.stop()
        s.err.seek(0)
        e = s.err.read()
        s.err.close()
        super().tearDown()
        s.assertEqual(e, "")

    def wait(s, seconds=5):
        end = time.time() + seconds
        while not s.tg.sent and time.time() < end:
            time.sleep(0.03)
        if not s.tg.sent:
            return None
        how, s.last, text, keys = s.tg.sent.pop(0)
        s.how = how
        s.keys = [b for row in keys for b in row]
        for _, data in s.keys:
            s.assertLessEqual(len(data.encode()), 64)
        return text

    def until(s, words):  # Two devices can come at the same moment.
        text = s.wait()
        while text and words not in text:
            text = s.wait()
        s.assertIn(words, text or "nothing")

    def quiet(s, seconds=1.2):
        s.assertIsNone(s.wait(seconds))

    def say(s, text, who=ME, chat=None):
        s.tg.push(
            message={
                "message_id": 1,
                "from": {"id": who},
                "chat": {"id": chat or who},
                "date": int(time.time()),
                "text": text,
            }
        )
        return s.wait() if who == ME and not chat else s.quiet()

    def tap(s, label, who=ME, query="q"):
        data = [d for l, d in s.keys if l.startswith(label)]
        s.assertTrue(data, (label, s.keys))
        s.tg.push(
            callback_query={
                "id": query,
                "from": {"id": who},
                "message": {"message_id": s.last, "chat": {"id": who}},
                "data": data[0],
            }
        )
        return s.wait() if who == ME else s.quiet()

    def test_telegram_off(s):
        s.write("settings", "TELEGRAM=0\n")
        s.ctl("knock", mac(1))
        s.quiet()

    def test_only_me(s):
        s.say("/menu", 666)
        s.say("/menu", ME, -100)
        s.assertIn("482913", s.say("/menu"))
        s.tap("New visit", 666)

    def test_new_daily_code(s):
        s.say("/menu")
        s.assertIn("old one stops", s.tap("New code"))
        s.assertEqual(s.read("code"), "482913\n")
        code = re.search(r"\d{6}", s.tap("Yes"))[0]
        s.assertEqual(s.read("code"), code + "\n")
        s.assertEqual(s.ctl("try", mac(1), "482913"), "expired 5")
        s.assertEqual(s.ctl("try", mac(1), code), "connected 5")
        s.assertIn(code, s.tap("Message to send"))
        s.assertIn("old one stops", s.say("/newcode"))
        s.assertEqual(s.read("code"), code + "\n")

    def test_visit_by_buttons_and_undo(s):
        s.say("/menu")
        s.tap("New visit")
        s.tap("A group")
        s.assertIn("Miller", s.say("Miller"))
        code = re.search(r"\d{6}", s.tap("5 days"))[0]
        s.assertEqual(s.how, "editMessageText")
        s.assertIn(code, s.tap("Message to send"))
        s.ctl("try", mac(1), code)
        before = s.read("guests"), s.read("visits")
        s.say("/menu")
        s.tap("Visits")
        s.tap("Miller")
        s.assertIn("1 device goes offline", s.tap("End visit"))
        s.assertIn("too late", s.tap("Yes", query="old"))
        s.say("/menu")
        s.tap("Visits")
        s.tap("Miller")
        s.tap("End visit")
        s.tap("Yes")
        s.assertEqual(s.ctl("try", mac(1), code), "expired 5")
        s.assertIn("Undone", s.tap("Undo"))
        s.assertEqual((s.read("guests"), s.read("visits")), before)

    def test_family_is_one_message(s):
        s.ctl("knock", mac(1))
        s.assertIn("Someone wants", s.wait())
        first = s.last
        for n in (2, 3):
            s.ctl("knock", mac(n))
            s.until("%d devices" % n)
            s.assertEqual((s.how, s.last), ("editMessageText", first))
        s.ctl("leave", mac(2))
        s.until("2 devices")
        s.tap("Let in all")
        s.tap("Type a name")
        s.say("Baker")
        s.assertIn("2 devices online", s.tap("3 days"))
        s.assertEqual({g[0] for g in s.rows("guests")}, {mac(1), mac(3)})
        s.assertEqual(len(s.rows("visits")), 1)

    def test_sound_every_five_minutes(s):
        s.ctl("knock", mac(1))
        s.wait()
        s.ctl("knock", mac(2))
        s.wait()
        s.ctl("tick")
        while s.wait(1):
            s.assertEqual(s.how, "editMessageText")
        s.older("guest-group", 1, 301)
        s.ctl("tick")
        s.assertIn("2 devices", s.wait())
        s.assertEqual(s.how, "sendMessage")
        s.assertIn("newer message", s.wait())

    def test_not_now(s):
        s.ctl("knock", mac(1))
        s.wait()
        s.assertIn("for 1 hour", s.tap("Not now"))
        s.ctl("leave", mac(1))
        s.ctl("knock", mac(1))
        s.quiet()
        s.older("notnow", 3, 7200)
        s.older("guest-alerts", 1, 2000)
        s.ctl("leave", mac(1))
        s.ctl("knock", mac(1))
        s.assertIn("Not now once before", s.wait())
        s.assertIn("until midnight", s.tap("Not now"))
        s.tap("Let in")
        s.tap("Type a name")
        s.say("Jun")
        s.tap("1 hour")
        s.assertEqual(s.rows("notnow"), [])

    def test_block_and_unblock(s):
        s.ctl("knock", mac(1))
        s.wait()
        s.assertIn("Block", s.tap("Block"))
        s.tap("Yes")
        s.assertEqual(s.ctl("inside", mac(1)), "no")
        s.tap("Blocked list")
        s.tap("Unknown device")
        s.assertEqual(s.read("blocked"), "")

    def test_guessing(s):
        for r in range(2):
            for i in range(5):
                s.ctl("try", mac(1), "00000%d" % i)
            if r == 0:
                s.quiet()
                s.write("guest-fails-list", "")
        s.assertIn("locked out twice", s.wait())
        s.tap("Give tries back")
        s.assertEqual(s.ctl("look", mac(1)), "enter 5")
        s.write("guest-fails-list.total", "29\n")
        s.ctl("try", mac(2), "000000")
        s.assertIn("30 wrong codes", s.wait())
        s.write("guest-fails-list.total", "99\n")
        s.ctl("try", mac(3), "000000")
        s.assertIn("100 wrong codes", s.wait())


if __name__ == "__main__":
    unittest.main()
