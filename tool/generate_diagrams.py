import sys, html
OUT = sys.argv[1]
FONT = "Inter, 'Segoe UI', Roboto, 'DejaVu Sans', Arial, sans-serif"
INK, MUTED, LINE = "#1B1F3B", "#5A6078", "#C9CFE6"
PRIMARY = "#3D5AFE"

def esc(s): return html.escape(s)

class Svg:
    def __init__(s, w, h):
        s.w, s.h, s.parts, s.late = w, h, [], []
    def add(s, x): s.parts.append(x)
    def text(s, x, y, t, size=14, weight=400, color=INK, anchor="start", mono=False, halo=None, late=False):
        fam = "'JetBrains Mono', 'DejaVu Sans Mono', monospace" if mono else FONT
        h = f' stroke="{halo}" stroke-width="7" stroke-linejoin="round" paint-order="stroke"' if halo else ''
        el = f'<text x="{x}" y="{y}" font-family="{fam}" font-size="{size}" font-weight="{weight}" fill="{color}" text-anchor="{anchor}"{h}>{esc(t)}</text>'
        (s.late if late else s.parts).append(el)
    def band(s, y, h, label, fill, accent):
        s.add(f'<rect x="24" y="{y}" width="{s.w-48}" height="{h}" rx="20" fill="{fill}"/>')
        s.add(f'<rect x="24" y="{y}" width="6" height="{h}" rx="3" fill="{accent}"/>')
        s.text(48, y+28, label, 13, 700, accent, halo=fill, late=True)
    def box(s, x, y, w, h, title, lines=(), accent=PRIMARY, fill="#FFFFFF", icon=None, center=False):
        s.add(f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="14" fill="{fill}" stroke="{LINE}" stroke-width="1.2"/>')
        s.add(f'<rect x="{x}" y="{y+14}" width="4" height="{h-28}" rx="2" fill="{accent}"/>')
        tx = x + (w/2 if center else 18); anchor = "middle" if center else "start"
        s.text(tx, y+28, (icon+"  " if icon else "")+title, 15, 700, INK, anchor)
        for i, l in enumerate(lines):
            s.text(tx, y+50+i*19, l, 12.5, 400, MUTED, anchor)
    def arrow(s, x1, y1, x2, y2, color="#7C87B8", label=None, dash=False, lx=None, ly=None):
        d = ' stroke-dasharray="6 5"' if dash else ''
        s.add(f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="{color}" stroke-width="2"{d} marker-end="url(#ah)"/>')
        if label:
            s.text(lx if lx is not None else (x1+x2)/2+8, ly if ly is not None else (y1+y2)/2+4, label, 11.5, 600, color)
    def elbow(s, pts, label=None, lx=0, ly=0, halo="#FFFFFF"):
        d = "M" + " L".join(f"{x},{y}" for x, y in pts)
        s.add(f'<path d="{d}" fill="none" stroke="#7C87B8" stroke-width="2" stroke-linejoin="round" marker-end="url(#ah)"/>')
        if label: s.text(lx, ly, label, 11.5, 700, "#5C6699", "middle", halo=halo, late=True)
    def pill(s, x, y, w, t, fill, color):
        s.add(f'<rect x="{x}" y="{y}" width="{w}" height="26" rx="13" fill="{fill}"/>')
        s.text(x+w/2, y+17.5, t, 12, 700, color, "middle")
    def render(s, title, subtitle):
        head = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{s.w}" height="{s.h}" viewBox="0 0 {s.w} {s.h}">'
                '<defs><marker id="ah" viewBox="0 0 10 10" refX="9" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse">'
                '<path d="M0,0 L10,5 L0,10 z" fill="#7C87B8"/></marker>'
                f'<linearGradient id="brand" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#4A5C92"/><stop offset="1" stop-color="#735471"/></linearGradient></defs>'
                f'<rect width="{s.w}" height="{s.h}" fill="#F6F7FB"/>'
                '<rect x="24" y="22" width="44" height="44" rx="13" fill="url(#brand)"/>'
                '<path transform="translate(33,30) scale(1.08)" fill="#fff" d="M12 1 3 5v6c0 5.55 3.84 10.74 9 12 5.16-1.26 9-6.45 9-12V5l-9-4z"/>')
        t = Svg(s.w, s.h); t.text(82, 43, title, 24, 800); t.text(82, 63, subtitle, 13.5, 400, MUTED)
        return head + "".join(t.parts) + "".join(s.parts) + "".join(s.late) + "</svg>"

# ---------------------------------------------------------------- architecture
a = Svg(1400, 1010)
a.pill(1150, 30, 220, "No INTERNET permission", "#E6F4EA", "#1E7B45")

a.band(90, 205, "UI LAYER  ·  Flutter  ·  lib/ui", "#EEF1FF", PRIMARY)
ui = [("Setup", ["Create vault", "Restore backup"]), ("Lock", ["Master password", "Phone-lock unlock"]),
      ("Passwords", ["Search · filters", "Phone / tablet panes"]), ("Detail & Edit", ["Copy · reveal", "Strength meter"]),
      ("Generator", ["Secure random", "Length · charsets"]), ("Settings", ["Auto-lock · clipboard", "Change password"]),
      ("Backup", ["Save .svbackup", "Merge / replace"])]
bw, gap, x0 = 172, 12, 48
for i, (t, l) in enumerate(ui):
    a.box(x0+i*(bw+gap), 132, bw, 92, t, l)
a.text(700, 258, "PrivacyShield (hides app in task switcher)  ·  touch listener resets idle timer  ·  all screens closed on lock", 12.5, 600, PRIMARY, "middle")
a.text(700, 279, "Adaptive layout: < 600 dp single pane  ·  ≥ 840 dp list + detail side by side", 12.5, 400, MUTED, "middle")

a.arrow(700, 296, 700, 336)
a.band(336, 120, "STATE  ·  lib/core/vault_controller.dart", "#F3EEFF", "#7B4FD6")
a.box(48, 374, 1304, 66, "VaultController", [
    "status: setup → locked ⇄ unlocked   ·   auto-lock (on background + 5 min idle)   ·   brute-force throttle   ·   serialized encrypted saves   ·   backup import/export"],
    accent="#7B4FD6")

core = [("VaultCrypto", ["AES-256-GCM", "Argon2id (isolate)", "Secure random keys"], "crypto.dart"),
        ("VaultRepository", ["vault.svault file", "Atomic writes", "Unlock-attempt guard"], "vault_repository.dart"),
        ("DeviceKeyStore", ["Phone-lock unlock", "biometric_storage", "Invalidation handling"], "device_key_store.dart"),
        ("VaultBackup", [".svbackup format", "Own password + salt", "Tamper detection"], "backup.dart"),
        ("Password tools", ["Generator", "Strength estimate"], "password_tools.dart"),
        ("PlatformBridge", ["MethodChannel", "Sensitive clipboard", "Device-lock status"], "platform_bridge.dart")]
a.band(500, 200, "CORE SERVICES  ·  pure Dart  ·  lib/core", "#EAF6F3", "#00897B")
cw, cg = 206, 13
cx = [48+i*(cw+cg) for i in range(6)]
for i, (t, l, f) in enumerate(core):
    a.box(cx[i], 540, cw, 140, t, l, accent="#00897B")
    a.text(cx[i]+18, 668, f, 11, 400, "#00897B", mono=True)
for i in range(6):
    a.arrow(cx[i]+cw/2, 440, cx[i]+cw/2, 538)

a.band(744, 236, "PLATFORM  ·  Android / iOS", "#FFF3E8", "#E8710A")
plat = [("App-private storage", ["vault.svault (encrypted)", "guard.json", "Cloud backup disabled"], 1),
        ("Android Keystore / iOS Keychain", ["Hardware-backed key", "Released only after fingerprint,", "face, PIN or pattern"], 2),
        ("System file picker", ["Drive · Downloads · USB", "Used for .svbackup files", "No storage permission"], 3),
        ("MainActivity.kt", ["FLAG_SECURE: no screenshots", "Sensitive clipboard + auto-clear", "isDeviceSecure check"], 5)]
pw, pg = 316, 13
for i, (t, l, src) in enumerate(plat):
    x = 48+i*(pw+pg)
    a.box(x, 786, pw, 118, t, l, accent="#E8710A")
    sx, tx = cx[src]+cw/2, (x+pw-70 if i == 0 else x+pw/2)
    a.elbow([(sx, 682), (sx, 722), (tx, 722), (tx, 784)])
a.text(700, 940, "Release build: R8 shrink + obfuscation  ·  allowBackup=false  ·  no cleartext traffic  ·  minSdk 24", 12.5, 600, "#E8710A", "middle")
a.text(700, 962, "Dependencies: cryptography · biometric_storage · path_provider · file_picker", 12.5, 400, MUTED, "middle")
open(f"{OUT}/architecture.svg", "w").write(a.render("SecureVault: App architecture", "Offline, encrypted password manager · Flutter (Android & iOS)"))

# --------------------------------------------------------------- encryption flow
e = Svg(1400, 760)
G, O, P = "#00897B", "#E8710A", "#7B4FD6"
e.band(92, 420, "UNLOCKING & ENCRYPTION AT REST", "#EEF1FF", PRIMARY)
# inputs
e.box(48, 140, 230, 70, "Master password", ["You type it to unlock"], accent=PRIMARY)
e.box(48, 300, 230, 70, "Phone lock", ["Fingerprint · face · PIN"], accent=O)
# master path
e.arrow(280, 175, 340, 175)
e.box(342, 135, 250, 82, "Argon2id", ["32 MiB memory · 2 passes", "random 128-bit salt"], accent=PRIMARY)
e.arrow(594, 175, 650, 175)
e.box(652, 140, 220, 70, "Key-encryption key", ["256-bit · never stored"], accent=PRIMARY)
e.elbow([(874, 175), (1037, 175), (1037, 212)], "AES-GCM unwrap", 955, 166, "#EEF1FF")
# phone path
e.arrow(280, 335, 340, 335)
e.box(342, 295, 530, 82, "Android Keystore / iOS Keychain", ["Holds a copy of the vault key in secure hardware;", "usable for 5 s only after a successful phone-lock check"], accent=O)
e.elbow([(874, 335), (1037, 335), (1037, 300)], "releases after auth", 955, 356, "#EEF1FF")
# DEK
e.add('<rect x="942" y="214" width="190" height="84" rx="16" fill="url(#brand)"/>')
e.text(1037, 248, "Vault key", 17, 800, "#FFFFFF", "middle")
e.text(1037, 270, "random 256-bit", 12.5, 500, "#E9E6FF", "middle")
e.arrow(1134, 256, 1176, 256)
e.box(1178, 200, 176, 112, "vault.svault", ["AES-256-GCM", "entries + settings", "on-device only"], accent=G)
e.text(700, 425, "Wrong password, wrong key or a single changed byte → GCM authentication fails → nothing is decrypted", 13, 600, "#C62828", "middle")
e.text(700, 450, "5 wrong attempts → delay starting at 30 s, doubling up to 1 hour", 12.5, 400, MUTED, "middle")
e.text(700, 472, "On lock: vault key zeroed in memory, decrypted items dropped, pending clipboard cleared", 12.5, 400, MUTED, "middle")

e.band(540, 196, "ENCRYPTED BACKUP (.svbackup)", "#F3EEFF", P)
e.box(48, 590, 230, 70, "Backup password", ["Chosen when backing up"], accent=P)
e.arrow(280, 625, 340, 625)
e.box(342, 585, 250, 82, "Argon2id", ["new random salt", "per backup"], accent=P)
e.arrow(594, 625, 650, 625)
e.box(652, 590, 220, 70, "Backup key", ["256-bit · never stored"], accent=P)
e.elbow([(874, 625), (996, 625)], "AES-256-GCM", 935, 614, "#F3EEFF")
e.box(998, 585, 356, 82, ".svbackup file", ["Header reveals no contents, not even item count.", "Restore on any phone · merge or replace"], accent=P)
e.text(700, 700, "Vault entries are re-encrypted for the backup; the vault key itself never leaves the phone.", 12.5, 400, MUTED, "middle")
open(f"{OUT}/encryption-flow.svg", "w").write(e.render("SecureVault: Key hierarchy & encryption", "How your passwords are protected on the phone and in backups"))
print("ok")
