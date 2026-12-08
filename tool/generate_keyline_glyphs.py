import argparse
import re
import subprocess
import xml.etree.ElementTree as ET
from pathlib import Path


revision = 'e92f8f5e3f5bfe99851fd48ebf0f3e7f1ae7d526'
root = Path(__file__).resolve().parent.parent
parser = argparse.ArgumentParser()
parser.add_argument('source', type=Path, help='Keyline Icons checkout at the pinned revision')
args = parser.parse_args()
actual = subprocess.check_output(
    ['git', '-C', str(args.source), 'rev-parse', 'HEAD'], text=True,
).strip()
if actual != revision:
    raise ValueError(f'Expected Keyline {revision}, got {actual}')

mirrored = {
    'arrow-left', 'chevron-left', 'chevron-right', 'undo', 'redo',
    'list-sort', 'text-align-start', 'text-wrap', 'list-plus',
    'list-checks', 'list-filter', 'skip-forward',
    'panel-left-open', 'panel-left-close',
}


def shapes(name, style):
    svg = ET.parse(args.source / f'icons/{style}/{name}.svg').getroot()
    if svg.attrib['viewBox'] != '0 0 24 24':
        raise ValueError(f'Unexpected grid: {name}')
    lines = []
    for element in svg:
        if element.tag != '{http://www.w3.org/2000/svg}path':
            raise ValueError(f'Unsupported element: {element.tag}')
        attributes = svg.attrib | element.attrib
        filled = attributes.get('fill', 'black') != 'none'
        stroked = attributes.get('stroke', 'none') != 'none'
        if filled == stroked or (stroked and attributes['stroke-width'] != '2'):
            raise ValueError(f'Unsupported paint: {name}/{style}')
        lines.extend([
            '      GlyphPath(',
            f"        '{element.attrib['d']}',",
            '        role: GlyphRole.line,',
        ])
        if filled:
            lines.append('        solid: true,')
        if attributes.get('fill-rule') == 'evenodd':
            lines.append('        fillType: PathFillType.evenOdd,')
        lines.append('      ),')
    return lines


names = sorted(set(re.findall(
    r'_KeylineGlyphs\.(\w+)',
    (root / 'lib/ui/icons/app_glyphs.dart').read_text(),
)))
output = [
    '// GENERATED CODE - run tool/generate_keyline_glyphs.py with the pinned checkout.',
    '// Copyright (c) 2026 Keyline Icons. MIT: assets/images/KEYLINE_LICENSE.txt',
    f'// Source: https://github.com/keyline-icons/keyline-icons/tree/{revision}',
    '',
    "part of 'app_glyphs.dart';",
    '',
    'abstract final class _KeylineGlyphs {',
]
for identifier in names:
    name = re.sub(r'([A-Z])', r'-\1', identifier).lower()
    output.extend([f'  static const {identifier} = Glyph(', '    ['])
    output.extend(shapes(name, 'stroke'))
    output.extend(['    ],', '    weight: 2,', '    filledShapes: ['])
    output.extend(shapes(name, 'fill'))
    output.append('    ],')
    if name in mirrored:
        output.append('    matchTextDirection: true,')
    output.extend(['  );', ''])
output.extend(['}', ''])
(root / 'lib/ui/icons/keyline_glyphs.dart').write_text('\n'.join(output))
(root / 'assets/images/KEYLINE_LICENSE.txt').write_text(
    f'Keyline Icons — https://github.com/keyline-icons/keyline-icons\n'
    f'Revision: {revision}\n\n'
    + (args.source / 'LICENSE').read_text(),
)
print(f'Generated {len(names)} Keyline outline/fill pairs and bundled MIT notice')
