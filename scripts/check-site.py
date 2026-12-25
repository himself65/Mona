"""Check the static Pages bundle, including the assets selected by app.js."""
from html.parser import HTMLParser
from pathlib import Path
import re
from urllib.parse import urlsplit

root = Path(__file__).resolve().parents[1] / "site"
html = (root / "index.html").read_text(encoding="utf-8")
css = (root / "styles.css").read_text(encoding="utf-8")
js = (root / "app.js").read_text(encoding="utf-8")
paths = set()
refs = set()
ids = set()
scenes = set()
captions = set()


def require(condition, message):
    if not condition:
        raise SystemExit(message)


class Page(HTMLParser):
    def handle_starttag(self, tag, attrs):
        item = dict(attrs)
        if "id" in item:
            require(item["id"] not in ids, f"Duplicate ID in {tag}")
            ids.add(item["id"])
        if "data-action" in item:
            paths.add(f"assets/{item['data-action']}.webp")
        if "data-scene" in item:
            scene = item["data-scene"]
            paths.update([f"assets/{scene}.mp4", f"assets/{scene}.jpg"])
            scenes.add(scene)
        if "data-caption" in item:
            captions.add(item["data-caption"])
        for attr in ("href", "src", "poster"):
            if attr not in item:
                continue
            link = urlsplit(item[attr])
            if link.scheme:
                require(link.scheme == "https", "Expected an HTTPS link")
            elif link.path:
                paths.add(link.path)
            elif link.fragment:
                refs.add(link.fragment)


Page().feed(html)
require(refs <= ids, f"Missing sections: {refs - ids}")
require(scenes and scenes == captions, "Every scene needs a caption")
require("/releases/latest/download/Mona-macOS.zip" in html, "Missing download")
require("cat-cursor-xi.vercel.app/" in html and "x.com/bitan_builds/" in html,
        "Missing inspiration links")
require(not re.search(r"[\u3400-\u9fff]", html + css + js), "The website must be in English")
paths.update(re.findall(r'url\("([^"]+)"\)', css))
paths.update(re.findall(r'"(assets/[^"]+\.webp)"', js))
paths.update(["assets/meow.webp", "assets/Nunito-OFL.txt", "index.html"])
for name in paths:
    file = root / name
    require(root in file.resolve().parents and file.is_file() and file.stat().st_size,
            f"Missing or invalid file: {name}")
for file in root.rglob("*"):
    require(not file.is_symlink(), "Unexpected symbolic link")
    if file.is_file() and file.name != ".DS_Store":
        require(file.relative_to(root).as_posix() in paths, f"Unexpected website file: {file.name}")
print(f"Verified {len(paths)} files and {len(scenes)} scenes")
