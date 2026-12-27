#!/usr/bin/env python3
"""PiGallery2 UI-/Responsive-/PWA-QA mit Playwright.

Beispiele:
  python3 harness/ui_check.py --base-url http://10.120.1.75:8080 --password GEHEIM --screens-dir /tmp/pg2-shots
  python3 harness/ui_check.py --base-url http://127.0.0.1:18080 --password GEHEIM --offline-check

Prüft (Upstream-UI von PiGallery2, unverändert):
  - Login-Seite: Felder sichtbar, Inputs >= 16 px (kein iOS-Auto-Zoom), Touch-Ziele
  - Mobile 320/360/375/390/414/430 px + Tablet/Desktop 768/1024/1280/1440/1920 px:
    kein horizontales Scrollen, scrollX bleibt 0
  - Funktion: Login, Galerie-Ordner, Ordneransicht mit geladenen Thumbnails, Lightbox
  - PWA: /manifest.json, Icons (SVG any+maskable, PNG 192/512, Apple-Touch 180), Meta-Tags
  - Service Worker / Offline: PiGallery2 v4 hat keinen Service Worker -> online-only
    (wird als HINWEIS ausgewiesen, nicht als Fehler des Hostings)
  - Browser-Konsole: keine unerwarteten JS-/Netzwerkfehler (erwartete 401-Sharing-
    Antworten der App werden ignoriert)
"""

from __future__ import annotations

import argparse
import io
import json
import sys
import urllib.request
from pathlib import Path

from playwright.sync_api import sync_playwright

try:
    from PIL import Image
except Exception:  # pragma: no cover
    Image = None

MOBILE_WIDTHS = [320, 360, 375, 390, 414, 430]
DESKTOP_WIDTHS = [768, 1024, 1280, 1440, 1920]
EXPECTED_CONSOLE_FRAGMENTS = [
    "401 (Unauthorized)",
    "Not authenticated sharing",
    "favicon",
]


class QA:
    def __init__(self, verbose: bool = False) -> None:
        self.verbose = verbose
        self.passed = 0
        self.failed = 0
        self.infos: list[str] = []
        self.failures: list[str] = []

    def check(self, cond: bool, name: str, detail: str = "") -> bool:
        if cond:
            self.passed += 1
            if self.verbose:
                print(f"  PASS {name}")
        else:
            self.failed += 1
            msg = name + (f" – {detail}" if detail else "")
            self.failures.append(msg)
            print(f"  FAIL {name}" + (f": {detail}" if detail else ""))
        return bool(cond)

    def info(self, text: str) -> None:
        self.infos.append(text)
        print(f"  INFO {text}")

    def finish(self) -> int:
        print(f"\nERGEBNIS: {self.passed}/{self.passed + self.failed} Prüfungen grün")
        if self.infos:
            print("Hinweise:")
            for i in self.infos:
                print(f"  - {i}")
        if self.failures:
            print("Fehlgeschlagen:")
            for f in self.failures:
                print(f"  - {f}")
        return 1 if self.failed else 0


def http_get(url: str) -> tuple[int, str, bytes]:
    try:
        with urllib.request.urlopen(url, timeout=10) as resp:
            ctype = resp.headers.get("Content-Type", "")
            return resp.status, ctype, resp.read()
    except Exception as exc:  # noqa: BLE001
        return 0, str(exc), b""


def check_pwa_http(qa: QA, base: str) -> None:
    print("\n== PWA-Bausteine (HTTP) ==")
    st, _, body = http_get(base + "/manifest.json")
    qa.check(st == 200, "GET /manifest.json -> 200", f"HTTP {st}")
    manifest = {}
    if st == 200:
        try:
            manifest = json.loads(body.decode("utf-8"))
        except Exception as exc:  # noqa: BLE001
            qa.check(False, "manifest.json ist valides JSON", str(exc))
    qa.check(manifest.get("name") == "PiGallery 2", "Manifest name", str(manifest.get("name")))
    qa.check(manifest.get("display") == "standalone", "Manifest display=standalone", str(manifest.get("display")))
    qa.check(bool(manifest.get("start_url")), "Manifest start_url vorhanden", str(manifest.get("start_url")))
    qa.check(bool(manifest.get("theme_color")), "Manifest theme_color", str(manifest.get("theme_color")))
    qa.check(bool(manifest.get("background_color")), "Manifest background_color", str(manifest.get("background_color")))
    if not manifest.get("short_name"):
        qa.info("Upstream: manifest.json hat kein short_name (nur name) – Chrome/iOS nutzen name")

    icons = manifest.get("icons", [])
    def has_icon(ctype: str, size: str = "", purpose: str = "") -> bool:
        for ic in icons:
            if ic.get("type") == ctype and (not size or ic.get("sizes") == size) and (not purpose or ic.get("purpose") == purpose):
                return True
        return False

    qa.check(has_icon("image/png", "192x192"), "Manifest-Icon PNG 192x192")
    qa.check(has_icon("image/png", "512x512"), "Manifest-Icon PNG 512x512")
    qa.check(has_icon("image/svg+xml", purpose="maskable"), "Manifest-Icon maskable (SVG)")
    qa.check(has_icon("image/svg+xml", purpose="any"), "Manifest-Icon any (SVG)")

    for path, expected in [
        ("/icon_auto.svg", None),
        ("/icon_padding_auto.svg", None),
        ("/icon_192.png", (192, 192)),
        ("/icon_512.png", (512, 512)),
        ("/icon_180.png", (180, 180)),
    ]:
        st, ctype, data = http_get(base + path)
        qa.check(st == 200, f"GET {path} -> 200", f"HTTP {st}")
        if expected and st == 200 and Image is not None:
            try:
                w, h = Image.open(io.BytesIO(data)).size
                qa.check((w, h) == expected, f"{path} ist {expected[0]}x{expected[1]}", f"ist {w}x{h}")
            except Exception as exc:  # noqa: BLE001
                qa.check(False, f"{path} lesbar", str(exc))
        if path.endswith(".svg"):
            qa.check("svg" in ctype, f"{path} Content-Type svg", ctype)

    st, _, html = http_get(base + "/")
    text = html.decode("utf-8", errors="replace")
    qa.check('rel="manifest"' in text, "index.html verlinkt manifest.json")
    qa.check("viewport-fit=cover" in text, "viewport-fit=cover")
    qa.check('name="theme-color"' in text, "meta theme-color")
    qa.check('rel="apple-touch-icon"' in text, "apple-touch-icon verlinkt")
    qa.check('name="apple-mobile-web-app-capable"' in text, "apple-mobile-web-app-capable")

    # Service Worker: PiGallery2 v4 liefert keinen aus.
    sw_found = []
    for path in ("/sw.js", "/ngsw-worker.js", "/service-worker.js"):
        st, _, _ = http_get(base + path)
        if st == 200:
            sw_found.append(path)
    if sw_found:
        qa.info(f"Service Worker gefunden: {', '.join(sw_found)}")
    else:
        qa.info("Kein Service Worker (Upstream PiGallery2 v4): App ist online-only, keine Offline-App-Shell")


def attach_collectors(page, errors: list[str]) -> None:
    def on_pageerror(exc):
        errors.append(f"pageerror: {exc}")

    def on_console(msg):
        if msg.type != "error":
            return
        txt = msg.text
        if any(frag in txt for frag in EXPECTED_CONSOLE_FRAGMENTS):
            return
        errors.append(f"console: {txt[:200]}")

    def on_response(resp):
        if resp.status >= 400 and resp.url.startswith(page.url.split("/gallery")[0]):
            if any(frag in resp.url for frag in ("/pgapi/share", "/pgapi/notifications")):
                return
            if resp.status == 401 and "sharing" in resp.url.lower():
                return
            errors.append(f"HTTP {resp.status}: {resp.url}")

    page.on("pageerror", on_pageerror)
    page.on("console", on_console)
    page.on("response", on_response)


def login(page, base: str, username: str, password: str) -> None:
    page.goto(base + "/login", wait_until="networkidle")
    page.fill("#username", username)
    page.fill("#password", password)
    page.click("button[type=submit]")
    page.wait_for_load_state("networkidle")
    page.wait_for_timeout(900)
    # Release-Notes-Modal beim ersten Login wegklicken (falls sichtbar)
    for sel in ('button[aria-label="Close"]', "button.btn-close"):
        try:
            loc = page.locator(sel).first
            if loc.is_visible(timeout=800):
                loc.click()
                page.wait_for_timeout(300)
                break
        except Exception:  # noqa: BLE001
            pass


def layout_metrics(page) -> dict:
    return page.evaluate(
        """() => {
          const de = document.documentElement;
          const before = window.scrollX;
          window.scrollTo(200, 0);
          const after = window.scrollX;
          window.scrollTo(before, window.scrollY);
          return {
            innerWidth: window.innerWidth,
            scrollWidth: de.scrollWidth,
            bodyScrollWidth: document.body.scrollWidth,
            scrollXAfter: after,
            path: location.pathname + location.search,
          };
        }"""
    )


def wait_for_folders(page, timeout_ms: int = 15000) -> list[str]:
    """Wartet, bis die Galerie-Seite Ordner-Links gerendert hat (Angular-API-Latenz)."""
    try:
        page.wait_for_function(
            """() => [...document.querySelectorAll('a[href^="/gallery/"]')]
                     .some(a => { const h = a.getAttribute('href');
                                  return h && h !== '/gallery' && h !== '/gallery/'; })""",
            timeout=timeout_ms,
        )
    except Exception:  # noqa: BLE001
        pass
    return page.eval_on_selector_all(
        'a[href^="/gallery/"]',
        "els => [...new Set(els.map(e => e.getAttribute('href')))].filter(h => h && h !== '/gallery' && h !== '/gallery/')",
    )


def wait_for_images(page, timeout_ms: int = 15000) -> None:
    try:
        page.wait_for_function(
            """() => [...document.images].filter(i => i.offsetParent !== null && i.naturalWidth > 0).length > 0""",
            timeout=timeout_ms,
        )
    except Exception:  # noqa: BLE001
        pass


def check_login_metrics(qa: QA, page, base: str) -> None:
    page.goto(base + "/login", wait_until="networkidle")
    m = page.evaluate(
        """() => {
          const inputs = [...document.querySelectorAll('input')].filter(e => e.offsetParent !== null);
          const btns = [...document.querySelectorAll('button[type=submit]')].filter(e => e.offsetParent !== null);
          return {
            inputs: inputs.map(e => ({ id: e.id, type: e.type, fs: parseFloat(getComputedStyle(e).fontSize),
                                       h: e.getBoundingClientRect().height, w: e.getBoundingClientRect().width })),
            submit: btns.map(e => ({ txt: e.innerText.trim(), w: e.getBoundingClientRect().width, h: e.getBoundingClientRect().height })),
            overflowX: getComputedStyle(document.documentElement).overflowX,
          };
        }"""
    )
    for inp in m["inputs"]:
        if inp["type"] in ("text", "password", "email", "number", "search"):
            qa.check(inp["fs"] >= 16, f"Login-Input #{inp['id']} font-size >= 16px", f"{inp['fs']}px")
    for b in m["submit"]:
        qa.check(b["h"] >= 40, f"Login-Button '{b['txt']}' Touch-Höhe >= 40px", f"{b['h']:.0f}px")


def check_flow(qa: QA, page, base: str, screens_dir: str) -> None:
    login(page, base, qa.username, qa.password)
    qa.check("/gallery" in page.url or page.url.rstrip("/") == base, "Login führt zur Galerie", page.url)
    body = page.inner_text("body")
    qa.check("PiGallery 2" in body, "Titel PiGallery 2 sichtbar")
    folders = wait_for_folders(page)
    if folders:
        qa.check(True, f"Galerie zeigt {len(folders)} Ordner", ", ".join(folders[:5]))
        folder_href = folders[0]
        page.click(f'a[href="{folder_href}"]')
        page.wait_for_load_state("networkidle")
        page.wait_for_timeout(1200)
        wait_for_images(page)
        imgs = page.eval_on_selector_all(
            "img",
            "els => els.filter(e => e.offsetParent !== null).map(e => ({ src: e.src, w: e.naturalWidth, h: e.naturalHeight }))",
        )
        loaded = [i for i in imgs if i["w"] > 0]
        qa.check(len(loaded) > 0, f"Ordneransicht lädt Thumbnails ({len(loaded)}/{len(imgs)})")
        if screens_dir:
            page.screenshot(path=str(Path(screens_dir) / "preview.png"))
        # Lightbox: erstes Foto anklicken
        first = page.locator("img.fade-in").first
        if first.count() > 0:
            first.click()
            page.wait_for_timeout(1000)
            overlay = page.eval_on_selector_all(
                "app-lightbox, .lightbox, [class*='lightbox']", "els => els.length"
            )
            qa.check(overlay > 0 or "?p=" in page.url, "Lightbox öffnet sich beim Klick auf ein Foto", page.url)
            page.keyboard.press("Escape")
            page.wait_for_timeout(400)
    else:
        qa.info("Keine Ordner in der Galerie gefunden – Funktionstest auf Login + Galerie beschränkt")
        if screens_dir:
            page.screenshot(path=str(Path(screens_dir) / "preview.png"))


def main() -> int:
    ap = argparse.ArgumentParser(description="PiGallery2 UI-/PWA-Check")
    ap.add_argument("--base-url", default="http://127.0.0.1:8080")
    ap.add_argument("--username", default="admin")
    ap.add_argument("--password", required=True)
    ap.add_argument("--screens-dir", default="")
    ap.add_argument("--offline-check", action="store_true", help="Offline-Reload testen (nur localhost/HTTPS)")
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()

    base = args.base_url.rstrip("/")
    qa = QA(verbose=args.verbose)
    qa.username = args.username
    qa.password = args.password
    screens = Path(args.screens_dir) if args.screens_dir else None
    if screens:
        screens.mkdir(parents=True, exist_ok=True)

    check_pwa_http(qa, base)

    with sync_playwright() as p:
        browser = p.chromium.launch()

        print("\n== Login-Seite (Desktop) ==")
        ctx = browser.new_context(viewport={"width": 1440, "height": 900})
        page = ctx.new_page()
        errors: list[str] = []
        attach_collectors(page, errors)
        page.goto(base + "/login", wait_until="networkidle")
        qa.check(page.title().startswith("PiGallery"), "Seitentitel beginnt mit PiGallery", page.title())
        qa.check(page.locator("#username").is_visible(), "Benutzername-Feld sichtbar")
        qa.check(page.locator("#password").is_visible(), "Passwort-Feld sichtbar")
        qa.check(page.locator("button[type=submit]").is_visible(), "Login-Button sichtbar")
        check_login_metrics(qa, page, base)
        ctx.close()

        print("\n== Funktion (Login, Galerie, Ordner, Lightbox, Konsole) ==")
        ctx = browser.new_context(viewport={"width": 1440, "height": 900})
        page = ctx.new_page()
        errors = []
        attach_collectors(page, errors)
        check_flow(qa, page, base, args.screens_dir or "")
        ctx.close()
        real_errors = [e for e in errors if not any(f in e for f in EXPECTED_CONSOLE_FRAGMENTS)]
        qa.check(len(real_errors) == 0, "Keine unerwarteten Browser-/Konsolenfehler", "; ".join(real_errors[:3]))

        print("\n== Mobile 320–430 px ==")
        for width in MOBILE_WIDTHS:
            ctx = browser.new_context(
                viewport={"width": width, "height": 844},
                is_mobile=True,
                has_touch=True,
                device_scale_factor=3,
            )
            page = ctx.new_page()
            errors = []
            attach_collectors(page, errors)
            check_login_metrics(qa, page, base)
            m_login = layout_metrics(page)
            qa.check(m_login["scrollWidth"] <= m_login["innerWidth"], f"{width}px Login: kein horizontales Scrollen",
                     f"scrollWidth={m_login['scrollWidth']} innerWidth={m_login['innerWidth']}")
            qa.check(m_login["scrollXAfter"] == 0, f"{width}px Login: scrollX bleibt 0", str(m_login["scrollXAfter"]))
            if screens and width == 320:
                page.screenshot(path=str(screens / "mobile-320-login.png"), scale="css")

            login(page, base, qa.username, qa.password)
            m_gallery = layout_metrics(page)
            qa.check(m_gallery["scrollWidth"] <= m_gallery["innerWidth"], f"{width}px Galerie: kein horizontales Scrollen",
                     f"scrollWidth={m_gallery['scrollWidth']} innerWidth={m_gallery['innerWidth']}")
            qa.check(m_gallery["scrollXAfter"] == 0, f"{width}px Galerie: scrollX bleibt 0", str(m_gallery["scrollXAfter"]))
            if m_gallery["innerWidth"] > width + 1:
                qa.info(f"{width}px Galerie: Layout-Viewport weitet sich auf {m_gallery['innerWidth']}px "
                        f"(Upstream-Navbar-Mindestbreite) – kein Scrollen, aber leichte Skalierung")
            folders = wait_for_folders(page)
            if folders:
                page.goto(base + folders[0], wait_until="networkidle")
                page.wait_for_timeout(1200)
                wait_for_images(page)
                m_folder = layout_metrics(page)
                qa.check(m_folder["scrollWidth"] <= m_folder["innerWidth"], f"{width}px Ordner: kein horizontales Scrollen",
                         f"scrollWidth={m_folder['scrollWidth']} innerWidth={m_folder['innerWidth']}")
                qa.check(m_folder["scrollXAfter"] == 0, f"{width}px Ordner: scrollX bleibt 0", str(m_folder["scrollXAfter"]))
                if screens:
                    if width == 320:
                        page.screenshot(path=str(screens / "mobile-320-folder.png"), scale="css")
                    if width == 390:
                        page.screenshot(path=str(screens / "preview-mobile.png"), scale="css")
            ctx.close()

        print("\n== Tablet/Desktop 768–1920 px ==")
        for width in DESKTOP_WIDTHS:
            ctx = browser.new_context(viewport={"width": width, "height": 900})
            page = ctx.new_page()
            errors = []
            attach_collectors(page, errors)
            login(page, base, qa.username, qa.password)
            m_gallery = layout_metrics(page)
            qa.check(m_gallery["scrollWidth"] <= m_gallery["innerWidth"], f"{width}px Galerie: kein horizontales Scrollen",
                     f"scrollWidth={m_gallery['scrollWidth']} innerWidth={m_gallery['innerWidth']}")
            qa.check(m_gallery["scrollXAfter"] == 0, f"{width}px Galerie: scrollX bleibt 0", str(m_gallery["scrollXAfter"]))
            folders = wait_for_folders(page)
            if folders:
                page.goto(base + folders[0], wait_until="networkidle")
                page.wait_for_timeout(1200)
                wait_for_images(page)
                m_folder = layout_metrics(page)
                qa.check(m_folder["scrollWidth"] <= m_folder["innerWidth"], f"{width}px Ordner: kein horizontales Scrollen",
                         f"scrollWidth={m_folder['scrollWidth']} innerWidth={m_folder['innerWidth']}")
                # :focus-visible per Tab-Navigation
                page.keyboard.press("Tab")
                focus = page.evaluate(
                    """() => { const el = document.activeElement; if (!el) return null;
                       const cs = getComputedStyle(el);
                       return { tag: el.tagName, outline: cs.outlineStyle + ' ' + cs.outlineWidth, shadow: cs.boxShadow }; }"""
                )
                qa.check(bool(focus), f"{width}px: Tab fokussiert ein Element", str(focus))
                if screens and width in (768, 1440):
                    page.screenshot(path=str(screens / f"desktop-{width}-folder.png"))
            ctx.close()

        if args.offline_check:
            print("\n== Offline-Verhalten (Secure Context) ==")
            ctx = browser.new_context(viewport={"width": 1280, "height": 800})
            page = ctx.new_page()
            login(page, base, qa.username, qa.password)
            sw = page.evaluate("async () => (navigator.serviceWorker ? (await navigator.serviceWorker.getRegistrations()).length : -1)")
            qa.info(f"Service-Worker-Registrierungen im Browser: {sw} (Upstream PiGallery2 v4: keine)")
            ctx.set_offline(True)
            try:
                page.reload(wait_until="domcontentloaded", timeout=8000)
                qa.info("Offline-Reload liefert eine Seite (kein Netzwerkfehler) – App-Shell wäre offline nutzbar")
            except Exception as exc:  # noqa: BLE001
                qa.info(f"Offline-Reload ohne Netz: Browser-Fehlerseite ({str(exc).splitlines()[0][:80]}) – "
                        "PiGallery2 ist online-only (kein Service Worker im Upstream)")
            ctx.set_offline(False)
            ctx.close()

        browser.close()

    return qa.finish()


if __name__ == "__main__":
    sys.exit(main())
