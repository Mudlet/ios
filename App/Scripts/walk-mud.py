#!/usr/bin/env python3
"""A small game to play the app against (a probe, not for main): walk-mud.py <log> writes "game <port> control <port>".
The game: a login with a hidden password, a grid of rooms with GMCP and a map to download, an interface by Client.GUI,
fights, bursts, MXP links. The control port answers GET /down?s=, /up, /drop, /stall?s=, /mark?name=, /sample?name=&s=,
/told (the commands taken in)."""
import http.server
import io
import json
import os
import random
import socket
import subprocess
import sys
import threading
import time
import urllib.parse
import zipfile

IAC, DONT, DO, WONT, WILL, SB, GA, SE = 255, 254, 253, 252, 251, 250, 249, 240
ECHO, NAWS, MXP, GMCP, TTYPE = 1, 31, 91, 201, 24
STARTED = time.time()
LOG = open(sys.argv[1], "a", buffering=1)
SIDE = 9
DIRS = {"n": (0, -1, "north"), "s": (0, 1, "south"), "e": (1, 0, "east"), "w": (-1, 0, "west")}
BACK = {"north": "n", "south": "s", "east": "e", "west": "w"}
PLACES = ["Market Square", "Narrow Lane", "Old Well", "Temple Steps", "Bakers' Row", "City Gate", "Quiet Garden",
          "Harbour Road", "Smithy", "Tannery"]
state = {"stall": 0.0, "down": False, "conns": [], "port": 0, "http": 0, "passwords": {}, "told": []}


def log(text):
    LOG.write(f"{time.time():.3f} {text}\n")


def num(x, y):
    return 1000 + y * SIDE + x


def exits(x, y):
    return {k: num(x + dx, y + dy) for k, (dx, dy, _) in DIRS.items() if 0 <= x + dx < SIDE and 0 <= y + dy < SIDE}


def title(x, y):
    return PLACES[(x * 3 + y * 7) % len(PLACES)]


def map_xml():
    rooms = []
    for y in range(SIDE):
        for x in range(SIDE):
            ways = "".join(f'<exit direction="{DIRS[k][2]}" target="{n}"/>' for k, n in exits(x, y).items())
            rooms.append(f'<room id="{num(x, y)}" area="1" title="{title(x, y)}" environment="1">'
                         f'<coord x="{x}" y="{-y}" z="0"/>{ways}</room>')
    return ('<?xml version="1.0" encoding="UTF-8"?>\n<map><areas><area id="1" name="Old Town"/></areas><rooms>'
            + "".join(rooms) + '</rooms><environments><environment id="1" name="Urban" color="7" htmlcolor="#c0c0c0"/>'
            '</environments></map>\n').encode()


GUI = r"""
walk = walk or {}
function walk.build()
  if walk.box then return end
  walk.box = Geyser.Container:new({name = "walkBox", x = 0, y = 0, width = "100%", height = 24})
  setBorderTop(24)
  walk.hp = Geyser.Gauge:new({name = "walkHp", x = "1%", y = 2, width = "48%", height = 20}, walk.box)
  walk.hp.front:setStyleSheet([[background-color: #a02020; border-radius: 4px;]])
  walk.hp.back:setStyleSheet([[background-color: #401010; border-radius: 4px;]])
  walk.mp = Geyser.Gauge:new({name = "walkMp", x = "51%", y = 2, width = "48%", height = 20}, walk.box)
  walk.mp.front:setStyleSheet([[background-color: #2040a0; border-radius: 4px;]])
  walk.mp.back:setStyleSheet([[background-color: #101840; border-radius: 4px;]])
end
function walk.vitals()
  walk.build()
  local v = gmcp.Char.Vitals
  walk.hp:setValue(tonumber(v.hp), tonumber(v.maxhp), "HP " .. v.hp .. "/" .. v.maxhp)
  walk.mp:setValue(tonumber(v.mp), tonumber(v.maxmp), "MP " .. v.mp .. "/" .. v.maxmp)
end
function walk.room()
  local n = tonumber(gmcp.Room.Info.num)
  if n and roomExists(n) then centerview(n) end
end
function doSpeedWalk() for _, d in ipairs(speedWalkDir) do send(d) end end
registerAnonymousEventHandler("gmcp.Char.Vitals", "walk.vitals")
registerAnonymousEventHandler("gmcp.Room.Info", "walk.room")
registerAnonymousEventHandler("sysMapDownloadEvent", "walk.room")
for i = 1, 20 do
  tempRegexTrigger("^You (hit|slash|pierce) .* skill" .. i .. " .*(\\d+) damage", function() selectString("damage", 1) fg("yellow") resetFormat() end)
end
tempRegexTrigger("^(\\w+) tells you '(.*)'$", function() selectCurrentLine() fg("cyan") resetFormat() end)
"""


def package():
    from xml.sax.saxutils import escape
    xml = ('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE MudletPackage>\n<MudletPackage version="1.001"><ScriptPackage>'
           '<Script isActive="yes" isFolder="no"><name>walkgui</name><packageName></packageName>'
           f'<script>{escape(GUI)}</script><eventHandlerList/></Script></ScriptPackage></MudletPackage>\n')
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w") as z:
        z.writestr("config.lua", 'mpackage = [[walkgui]]\ntitle = [[Old Town interface]]\nversion = [[1]]\n')
        z.writestr("walkgui.xml", xml)
    return out.getvalue()


class Player(threading.Thread):
    def __init__(self, conn):
        super().__init__(daemon=True)
        self.conn = conn
        self.stage = "name"
        self.x = self.y = 4
        self.hp = 480
        self.mp = 210
        self.lock = threading.Lock()
        self.wrong = 0
        self.fighting = False

    def raw(self, data):
        wait = state["stall"] - time.time()
        if wait > 0:
            time.sleep(wait)
        with self.lock:
            try:
                self.conn.sendall(data)
            except OSError:
                pass

    def say(self, text, end="\r\n"):
        self.raw((text + end).encode())

    def gmcp(self, name, value):
        self.raw(bytes([IAC, SB, GMCP]) + f"{name} {json.dumps(value)}".encode() + bytes([IAC, SE]))

    def prompt(self):
        self.raw(f"\x1b[31m{self.hp}h\x1b[0m, \x1b[34m{self.mp}m\x1b[0m ex- ".encode() + bytes([IAC, GA]))

    def vitals(self):
        self.gmcp("Char.Vitals", {"hp": str(self.hp), "maxhp": "500", "mp": str(self.mp), "maxmp": "250"})

    def echo(self, on):
        # The server echoes, so the client hides, while a password is typed
        self.raw(bytes([IAC, WILL if on else WONT, ECHO]))

    def look(self):
        ways = [DIRS[k][2] for k in exits(self.x, self.y)]
        self.gmcp("Room.Info", {"num": num(self.x, self.y), "name": title(self.x, self.y), "area": "Old Town",
                                "environment": "Urban", "exits": exits(self.x, self.y)})
        self.say(f"\x1b[1;33m{title(self.x, self.y)}\x1b[0m")
        self.say("The cobbles here are worn smooth by a hundred years of carts, and the houses lean in over the street "
                 "until their eaves almost touch. A lamp burns in one window, and somewhere a dog is barking.")
        self.say("\x1b[32mA town guard is here, leaning on his spear.\x1b[0m")
        self.say("\x1b[1;34mYou see exits leading " + ", ".join(ways[:-1]) + " and " + ways[-1] + ".\x1b[0m")

    def fight(self, seconds, rate):
        self.fighting = True
        foe = ["a scarred orc", "a cave troll", "the bandit chief"]
        end = time.time() + seconds
        k = 0
        start = time.time()
        log(f"fight begins {seconds}s at {rate}/s")
        while time.time() < end and self.fighting:
            k += 1
            who = random.choice(foe)
            hit = random.randint(5, 60)
            self.say(random.choice([
                f"\x1b[1;32mYou slash {who} with skill{k % 20 + 1} for \x1b[1;37m{hit}\x1b[1;32m damage!\x1b[0m",
                f"\x1b[31m{who.capitalize()} \x1b[1;31mclaws\x1b[0;31m at your left arm, and you bleed for {hit}.\x1b[0m",
                f"\x1b[36mA glowing shield of \x1b[1;36mforce\x1b[0;36m turns the blow of {who} aside.\x1b[0m",
                f"Dust and splinters fly as {who} misses you and strikes the wall, and the crowd draws further back.",
            ]))
            if k % 6 == 0:
                self.hp = max(40, min(500, self.hp + random.randint(-40, 38)))
                self.mp = max(10, min(250, self.mp + random.randint(-20, 19)))
                self.vitals()
                self.prompt()
                self.say("")
            delay = start + k / rate - time.time()
            if delay > 0:
                time.sleep(delay)
        self.fighting = False
        self.say("\x1b[1;32mThe last of them falls. FIGHT OVER.\x1b[0m")
        self.prompt()
        log(f"fight ended after {k} lines")

    def burst(self, n, name):
        out = []
        for k in range(n):
            out.append(f"\x1b[3{k % 7 + 1}mEntry {k:05d}\x1b[0m of the \x1b[1mchronicle\x1b[0m: a caravan came through the "
                       f"north gate with {k % 90 + 3} mules.\r\n")
        out.append(f"BURST {name} DONE\r\n")
        log(f"burst {name} of {n} sent")
        self.raw("".join(out).encode())
        self.prompt()

    def enter(self):
        self.stage = "in"
        self.raw(bytes([IAC, WILL, MXP]))
        self.say("\r\nWelcome back to \x1b[1mOld Town\x1b[0m. You have 2 unread messages.")
        self.gmcp("Client.Map", {"url": f"http://127.0.0.1:{state['http']}/map.xml"})
        self.gmcp("Client.GUI", {"version": "1", "url": f"http://127.0.0.1:{state['http']}/walkgui.mpackage"})
        self.look()
        self.vitals()
        self.prompt()

    def handle(self, line):
        hidden = self.stage in ("password", "new1", "new2")
        state["told"].append("(hidden)" if hidden else line)
        log(f"got {'(hidden)' if hidden else repr(line)}")
        if self.stage == "name":
            self.name = line.strip().capitalize()
            if not self.name:
                self.say("By what name do you wish to be known? ", "")
            elif self.name in state["passwords"]:
                self.stage = "password"
                self.echo(True)
                self.say("Password: ", "")
            else:
                self.stage = "sure"
                self.say(f"There is nobody called {self.name} here yet. Make a new character (y/n)? ", "")
        elif self.stage == "sure":
            if line.lower().startswith("y"):
                self.stage = "new1"
                self.echo(True)
                self.say(f"Choose a password for {self.name}: ", "")
            else:
                self.stage = "name"
                self.say("By what name do you wish to be known? ", "")
        elif self.stage == "new1":
            self.first = line
            self.stage = "new2"
            self.say("\r\nType it again to be sure: ", "")
        elif self.stage == "new2":
            self.echo(False)
            state["passwords"][self.name] = line
            self.enter()
        elif self.stage == "password":
            if line == state["passwords"][self.name]:
                self.echo(False)
                self.enter()
            else:
                self.wrong += 1
                if self.wrong == 3:
                    self.say("\r\nWrong password. Too many tries, goodbye.")
                    return False
                self.say("\r\nWrong password.\r\nPassword: ", "")
        else:
            return self.command(line)
        return True

    def command(self, line):
        words = line.split()
        what = words[0].lower() if words else ""
        what = BACK.get(what, what)
        if what in DIRS:
            dx, dy, _ = DIRS[what]
            if what in exits(self.x, self.y):
                self.x += dx
                self.y += dy
                self.look()
            else:
                self.say("There is no exit in that direction.")
        elif what in ("l", "look"):
            self.look()
        elif what == "score":
            self.say(f"You are \x1b[1m{self.name}\x1b[0m, a level 3 wanderer.")
            self.say("+----------------------+----------------------+----------------------+-------+")
            self.say("| Strength:         14 | Dexterity:        12 | Constitution:     13 | Gold  |")
            self.say("| Intelligence:     10 | Wisdom:           11 | Charisma:          9 |   123 |")
            self.say("+----------------------+----------------------+----------------------+-------+")
        elif what == "help":
            for k in range(30):
                self.say(f"  help topic {k:02d}: how to live a long life in Old Town, chapter {k}")
        elif what == "news":
            self.say("Read the news at https://www.example.org/oldtown/news?id=42 and tell your friends.")
            self.raw(b'\x1b[1zThe baker sells <SEND href="buy bread|look bread" hint="Bread|Buy it|Look at it">warm bread'
                     b'</SEND> and <SEND href="buy cake">cake</SEND>.\r\n')
        elif what == "fight":
            threading.Thread(target=self.fight, args=(int(words[1]), int(words[2])), daemon=True).start()
            return True
        elif what == "burst":
            self.burst(int(words[1]), words[2])
            return True
        elif what == "say":
            self.say(f"You say, '{' '.join(words[1:])}'")
        elif what == "quit":
            self.say("Farewell, traveller.")
            return False
        elif what:
            self.say(f"You {line}? Nothing happens.")
        self.prompt()
        return True

    def run(self):
        self.conn.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
        self.raw(bytes([IAC, WILL, GMCP, IAC, DO, NAWS]))
        self.say("\x1b[1;33m" + r"""
      ____  _     _   _____
     / __ \| | __| | |_   _|____      ___ __
    | |  | | |/ _` |   | |/ _ \ \ /\ / / '_ \
    | |__| | | (_| |   | | (_) \ V  V /| | | |
     \____/|_|\__,_|   |_|\___/ \_/\_/ |_| |_|""".replace("\n", "\r\n") + "\x1b[0m\r\n")
        self.say("      A small town with a long memory. 14 people are here tonight.\r\n")
        self.say("By what name do you wish to be known? ", "")
        buf, sub, i = bytearray(), None, 0
        data = bytearray()
        try:
            while True:
                got = self.conn.recv(65536)
                if not got:
                    log("the client closed")
                    return
                data += got
                while data:
                    if data[0] == IAC:
                        if len(data) < 2:
                            break
                        if data[1] in (DO, DONT, WILL, WONT):
                            if len(data) < 3:
                                break
                            del data[:3]
                        elif data[1] == SB:
                            end = data.find(bytes([IAC, SE]))
                            if end < 0:
                                break
                            if data[2] == NAWS:
                                size = data[3:end]
                                log(f"size {size[0] << 8 | size[1]}x{size[2] << 8 | size[3]}")
                            del data[:end + 2]
                        else:
                            del data[:2]
                        continue
                    b = data.pop(0)
                    if b == 10:
                        line = buf.decode("utf-8", "replace").rstrip("\r")
                        buf.clear()
                        wait = state["stall"] - time.time()
                        if wait > 0:
                            time.sleep(wait)
                        if not self.handle(line):
                            return
                    else:
                        buf.append(b)
        except OSError as e:
            log(f"connection ended: {e}")
        finally:
            self.fighting = False
            self.conn.close()


class Game:
    def __init__(self):
        self.srv = None
        self.up(0)

    def up(self, port):
        srv = socket.socket()
        srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        srv.bind(("127.0.0.1", port))
        srv.listen(8)
        self.srv = srv
        state["port"] = srv.getsockname()[1]
        threading.Thread(target=self.serve, args=(srv,), daemon=True).start()

    def serve(self, srv):
        while True:
            try:
                conn, _ = srv.accept()
            except OSError:
                return
            if self.srv is not srv:
                conn.close()
                return
            log("a connection")
            state["conns"].append(conn)
            Player(conn).start()

    def down(self):
        srv, self.srv = self.srv, None
        if srv:
            try:
                srv.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
            srv.close()
        self.drop()

    def drop(self):
        for conn in state["conns"]:
            try:
                conn.shutdown(socket.SHUT_RDWR)
            except OSError:
                pass
        state["conns"].clear()


class Control(http.server.BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def do_GET(self):
        url = urllib.parse.urlparse(self.path)
        q = {k: v[0] for k, v in urllib.parse.parse_qs(url.query).items()}
        body = b"ok"
        log(f"control {self.path}")
        if url.path == "/map.xml":
            body = map_xml()
        elif url.path == "/walkgui.mpackage":
            body = package()
        elif url.path == "/down":
            game.down()
        elif url.path == "/up":
            if game.srv is None:
                game.up(state["port"])
        elif url.path == "/drop":
            game.drop()
        elif url.path == "/stall":
            state["stall"] = time.time() + float(q["s"])
        elif url.path == "/told":
            body = "\n".join(state["told"][-20:]).encode()
        elif url.path == "/user":
            state["passwords"][q["name"]] = q["password"]
        elif url.path == "/appearance":
            simctl = ["xcrun", "simctl", "ui", "booted", "appearance"]
            if "to" in q:
                subprocess.run(simctl + [q["to"]], capture_output=True)
            body = subprocess.run(simctl, capture_output=True, text=True).stdout.strip().encode()
        elif url.path == "/sample":
            out = os.path.join(os.path.dirname(sys.argv[1]) or ".", f"walk-sample-{q['name']}.txt")
            pids = subprocess.run(["pgrep", "-x", "Mudlet"], capture_output=True, text=True).stdout.split()
            if pids:
                subprocess.Popen(["/usr/bin/sample", pids[-1], q.get("s", "5"), "-mayDie", "-file", out],
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            body = f"pids {pids}".encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


class ControlServer(http.server.ThreadingHTTPServer):
    # HTTPServer looks its own name up, which a Mac without a name server's answer waits half a minute for
    def server_bind(self):
        self.socket.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        self.socket.bind(self.server_address)
        self.server_address = self.socket.getsockname()
        self.server_name, self.server_port = "localhost", self.server_address[1]


game = Game()
control = ControlServer(("127.0.0.1", 0), Control)
state["http"] = control.server_address[1]
print(f"game {state['port']} control {state['http']}", flush=True)
control.serve_forever()
