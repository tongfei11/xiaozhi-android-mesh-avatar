"""Create a self-contained HTML export for inline review; keep formal sources separate."""
from pathlib import Path
import re
base = Path(__file__).resolve().parents[1] / 'prototypes/xiaozhi-avatar'
html = (base / 'prototype.html').read_text()
html = re.sub(r'<link rel="stylesheet" href="([^"]+)">', lambda m: '<style>' + (base / m[1]).read_text() + '</style>', html)
def embed(match):
    source = match[1]
    if any(source.endswith(name) for name in ['viewer.js', 'model.js', 'display-mode.js']):
        return ''
    return '<script>' + (base / source).read_text().replace('</script', '<\\/script') + '</script>'
html = re.sub(r'<script src="([^"]+)"></script>', embed, html)
html = html.replace('html, body { min-height: 100%; }', '')
(base / 'prototype/interactive.html').write_text(html)
