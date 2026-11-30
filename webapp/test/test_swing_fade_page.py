"""Page side of the run-16g swing zero-torque fade-out (Andy Nov 30 16:28-16:38), offline (in-process
fake echo, no sockets to the Speedgoat):
- 5433 '<49f': col 47 swing_fade_ms in use, col 48 swing_gain;
- 5436 [11] = swing_fade_ms (-1 off, 0 HARD CUT, 1..300, default 100). On a 49-float device the page
  NEVER sends 0 in [11] by accident: every torque-guard Confirm carries the echoed value in use;
  on 44 / 45-float builds [11] stays 0 (reserved there, ignored);
- the Advanced -> Torque guard field "Swing fade-out" (ms) goes through Confirm in one packet;
  -1, 0, 1..300 accepted, 0.5 / 301 / -2 refused (nothing sent); no read-only swing gain row;
- the row shows only when the device echoes it.

    python test/test_swing_fade_page.py
"""
import json
import os
import struct
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
APP = os.path.dirname(HERE)
sys.path.insert(0, APP)
sys.path.insert(0, HERE)
import _lowprio  # noqa: E402,F401

FAILS = []


def check(name, cond, got=None):
    print(("ok   " if cond else "FAIL ") + name + ("" if cond else f"   got: {got!r}"), flush=True)
    if not cond:
        FAILS.append(name)


def layouts():
    import echo_sizes as ES
    check("echo sizes end ... 45, 49; 16g tail = ramp step / cap, swing fade / gain",
          ES.ECHO_SIZES[-2:] == (45, 49) and ES.RUN16G_TAIL == ["assist_ramp_step", "assist_ramp_cap", "swing_fade_ms", "swing_gain"],
          (ES.ECHO_SIZES, ES.RUN16G_TAIL))
    con = json.load(open(os.path.join(APP, "config", "console_udp_layout.json"), encoding="utf-8"))
    cols = {c["column"]: c["name"] for c in con["columns"]}
    check("page console layout '<49f': col 47 swing_fade_ms, col 48 swing_gain",
          con["format"] == "<49f" and cols.get(47) == "swing_fade_ms" and cols.get(48) == "swing_gain", (con["format"], cols.get(47), cols.get(48)))
    g = json.load(open(os.path.join(APP, "config", "settings_guard_udp_layout.json"), encoding="utf-8"))
    f11 = [f for f in g["fields"] if f["index"] == 11]
    check("page 5436 layout: [11] = swing_fade_ms", f11 and f11[0]["name"] == "swing_fade_ms", f11)
    r1 = os.path.join(os.path.dirname(APP), "round1")
    if os.path.isdir(r1):
        for n in ("console_udp_layout.json", "settings_adv_udp_layout.json", "settings_guard_udp_layout.json"):
            check(f"page copy of {n} == round1 (16g final)",
                  json.load(open(os.path.join(APP, "config", n), encoding="utf-8")) == json.load(open(os.path.join(r1, n), encoding="utf-8")))


def packets():
    import udp_settings as U
    from fake_run14 import GUARD_FIELDS, GUARD_DEFAULTS
    for cols, swing, want11 in ((49, 100.0, 100.0), (49, -1.0, -1.0), (49, 0.0, 0.0), (49, 250.0, 250.0), (45, None, 0.0), (44, None, 0.0)):
        row = dict(zip(GUARD_FIELDS, GUARD_DEFAULTS), guard_seq=4.0)
        if swing is not None:
            row.update(swing_fade_ms=swing, swing_gain=1.0)
        sent = []
        lk = U.GuardLink({"udp": {"send_host": "127.0.0.1", "guard_port": 15436}}, lambda r=row, c=cols: (dict(r), 0.01, c),
                         sender=lambda data, addr: sent.append(struct.unpack("<12f", data)), start_thread=False,
                         layout_path=os.path.join(APP, "config", "settings_guard_udp_layout.json"))
        lk.tick()
        r = lk.press_many({"jam_apnm": 9.0})
        p = sent[-1] if sent else None
        check(f"{cols} floats (swing in use {swing}): an unrelated guard Confirm (jam 9) sends [11] = {want11}",
              r["ok"] and p is not None and p[11] == want11 and p[3 + GUARD_FIELDS.index("jam_apnm")] == 9.0, p)
        if cols == 49 and swing == 100.0:
            sent.clear()
            for v in (-1, 0, 1, 37.5, 300):
                r = lk.press_many({"swing_fade_ms": v})
                check(f"49 floats: Swing fade-out {v} -> one packet, [11] = {v}", r["ok"] and len(sent) == 1 and sent[0][11] == float(v), sent)
                sent.clear(); lk.pending.clear()
            for bad in (0.5, -2, 301, -0.5):
                r = lk.press_many({"swing_fade_ms": bad})
                check(f"49 floats: Swing fade-out {bad} refused, nothing sent", not r["ok"] and not sent, (r, sent))
            r = lk.press_many({"swing_gain": 0})
            check("swing gain is not a setting (refused, nothing sent)", not r["ok"] and not sent, (r, sent))
            # no 0 in [11] over many unrelated Confirms (the HARD CUT trap)
            for k in range(20):
                lk.pending.clear()
                lk.press_many({"jam_ms": 150 + k})
            check("49 floats: 20 unrelated guard Confirms never send 0 in [11]", sent and all(p[11] == 100.0 for p in sent),
                  [p[11] for p in sent])


def page():
    js = open(os.path.join(APP, "assets", "afo_console.js"), encoding="utf-8").read()
    check("Advanced -> Torque guard: 'Swing fade-out' (ms) row",
          "['swing_fade_ms', 'Swing fade-out', 'ms', 0," in js)
    check("no read-only swing gain row (Andy: no redundant readouts)", "swing_gain" not in js)
    check("the row shows only when the device echoes it", "if (f === 'swing_fade_ms') {" in js and "shas = (gv.values || {})[f] != null" in js)
    check("client check: -1 / 0 / 1..300 only", "if (f === 'swing_fade_ms' && x !== -1 && x !== 0 && x < 1)" in js)
    check("goes through Confirm (staged like every Torque-guard field)", js.count("stageAdv(inp, 'guard'") == 1)


layouts()
packets()
page()
print("\nFAILS:", FAILS)
sys.exit(1 if FAILS else 0)
