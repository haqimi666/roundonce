"""Build one offline page from the release module and the local interface."""
from base64 import b64encode
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parent
ENGINE = "_build/js/release/build/local/roundonce_lab/roundonce_lab.js"


def read(name):
    return (ROOT / name).read_text(encoding="utf8")


def build():
    subprocess.run(["moon", "build", ".", "--target", "js", "--release"],
                   cwd=ROOT, check=True)
    script = read("ui.mjs")
    for name in (ENGINE, "experiments.mjs"):
        label = f'"./{name}"'
        if script.count(label) != 1:
            raise ValueError(f"unexpected import of {name}")
        payload = b64encode((ROOT / name).read_bytes()).decode("ascii")
        script = script.replace(label, f'"data:text/javascript;base64,{payload}"')
    style = read("style.css")
    if "</script" in script.lower() or "</style" in style.lower():
        raise ValueError("inline closing tag")
    page = read("index.html")
    for marker, inline in [
        ('<link rel="stylesheet" href="style.css">', f"<style>{style}</style>"),
        ('<script type="module" src="ui.mjs"></script>', f'<script type="module">{script}</script>'),
    ]:
        if page.count(marker) != 1:
            raise ValueError(marker)
        page = page.replace(marker, inline)
    path = ROOT / "_build" / "RoundOnce.html"
    path.write_bytes(page.encode("utf8"))
    print(path)


if __name__ == "__main__":
    build()
