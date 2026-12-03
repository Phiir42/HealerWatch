"""Builds the HealerWatch logo files from tools/logo.svg (the icon art: a
rounded square, transparent outside it).

    python tools/make_logo.py   # needs Pillow, and Microsoft Edge or Chrome to draw the SVG; writes
      .github/icon.png             256 px, for the README
      .github/social-preview.png   1280x640, upload under the repo's Settings >
                                   General > Social preview
      HealerWatch/logo.tga         64 px, the in-game addon list icon
"""
import os, re, shutil, subprocess, sys, tempfile, time
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ADDON = "HealerWatch"
TGA = os.path.join(ROOT, ADDON, "logo.tga")
SVG = os.path.join(ROOT, "tools", "logo.svg")
BROWSERS = [
    r"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    r"C:\Program Files\Google\Chrome\Application\chrome.exe",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
    "google-chrome", "chromium", "chromium-browser", "msedge",
]


def browser():
    for b in BROWSERS:
        path = b if os.path.isabs(b) else shutil.which(b)
        if path and os.path.exists(path):
            return path
    sys.exit("no Edge or Chrome found to draw the SVG")


def render(size):
    """The SVG drawn at size x size with a transparent background."""
    # a scratch folder inside the repository, removed afterwards
    with tempfile.TemporaryDirectory(dir=ROOT, prefix=".logo-", ignore_cleanup_errors=True) as tmp:
        out = os.path.join(tmp, "logo.png")
        subprocess.run([
            browser(), "--headless=new", "--disable-gpu", "--no-first-run", "--hide-scrollbars",
            "--user-data-dir=" + os.path.join(tmp, "profile"),
            "--default-background-color=00000000",
            f"--window-size={size},{size}", "--screenshot=" + out,
            "file:///" + SVG.replace("\\", "/"),
        ], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        for _ in range(100):  # the browser can return before the file is on disk
            if os.path.exists(out):
                break
            time.sleep(0.2)
        else:
            sys.exit("the browser wrote no screenshot")
        time.sleep(0.3)
        return Image.open(out).convert("RGBA").copy()


def main():
    art = render(1024)
    if art.getpixel((0, 0))[3] != 0 or art.getpixel((512, 512))[3] != 255:
        sys.exit("the SVG did not draw as expected (corner should be clear, centre solid)")
    os.makedirs(os.path.join(ROOT, ".github"), exist_ok=True)

    art.resize((256, 256), Image.LANCZOS).save(os.path.join(ROOT, ".github", "icon.png"), optimize=True)

    # the social preview sits the icon on its own background colour
    with open(SVG, encoding="utf-8") as f:
        bg = re.search(r'<rect width="128" height="128"[^>]*fill="(#[0-9a-fA-F]{6})"', f.read()).group(1)
    preview = Image.new("RGBA", (1280, 640), bg)
    small = art.resize((480, 480), Image.LANCZOS)
    preview.paste(small, (400, 80), small)
    preview.convert("RGB").save(os.path.join(ROOT, ".github", "social-preview.png"), optimize=True)

    # 64x64 uncompressed TGA with alpha, as the game expects
    art.resize((64, 64), Image.LANCZOS).save(TGA, compression=None)
    print("wrote .github/icon.png, .github/social-preview.png,", os.path.relpath(TGA, ROOT))


if __name__ == "__main__":
    main()
