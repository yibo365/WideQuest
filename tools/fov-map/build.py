#!/usr/bin/env python3
"""Write fov-map.html: index.html with both photos inlined (base64), so the single file works anywhere —
double-click, a preview pane that loads it as data:, AirDrop, no server needed."""
import base64, pathlib
d = pathlib.Path(__file__).parent
html = (d / "index.html").read_text()
for name in ("fov0.jpg", "fov32.jpg"):
    b64 = base64.b64encode((d / name).read_bytes()).decode()
    html = html.replace(f'"{name}"', f'"data:image/jpeg;base64,{b64}"')
(d / "fov-map.html").write_text(html)
print("wrote", d / "fov-map.html", round(len(html) / 1e6, 1), "MB")
