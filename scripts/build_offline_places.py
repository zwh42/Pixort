#!/usr/bin/env python3
"""Build a compact, offline-only point-in-polygon database from pinned cn-atlas data.
No network calls. Reproduction inputs and their hashes are in research/offline-places.
GeoJSON positions are longitude/latitude (WGS84); do not apply GCJ/BD coordinate shifts.
"""
import hashlib
import json
from pathlib import Path
ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / 'research/offline-places'
OUT = ROOT / 'PhotoOrganize/Domain/Geography'
REVISION = '6e83a19923e39f2c0e58a0a7ad29b349b2a71b9f'
VERSION = 'cn-atlas-2023-' + REVISION[:8] + '-q5-v1'


def read(name):
    path = SOURCE / f'cn-atlas-{name}.json'
    return json.loads(path.read_text())['features']


def bounds(points):
    return [min(p[0] for p in points), min(p[1] for p in points), max(p[0] for p in points), max(p[1] for p in points)]


def convert(feature, province_ids):
    props, geometry = feature['properties'], feature['geometry']
    code = props['id']
    assert code.isdigit() and len(code) == 6
    assert code[:2] + '0000' in province_ids
    polygons = geometry['coordinates'] if geometry['type'] == 'MultiPolygon' else [geometry['coordinates']]
    assert geometry['type'] in ('Polygon', 'MultiPolygon')
    result = []
    for polygon in polygons:
        rings = []
        for ring in polygon:
            clean = []
            for lon, lat, *rest in ring:
                assert -180 <= lon <= 180 and -90 <= lat <= 90
                point = [round(lon, 5), round(lat, 5)]
                if not clean or clean[-1] != point:
                    clean.append(point)
            if clean and clean[0] != clean[-1]:
                clean.append(clean[0])
            if len(set(map(tuple, clean))) >= 3:
                rings.append(clean)
        if rings:
            result.append({'bounds': bounds(rings[0]), 'rings': rings})
    assert result
    return {'id': code, 'name': props['地名'], 'englishName': props['name'], 'provinceID': code[:2]+'0000',
            'bounds': bounds([p for polygon in result for p in polygon['rings'][0]]), 'polygons': result}


provinces = read('provinces')
ids = {p['properties']['id'] for p in provinces}
assert len(ids) == 34
prefectures = read('prefectures')
# Direct-administered counties are not represented as cities; keep province-level fallback there.
# Municipalities/SARs and Taiwan's province geometry are already represented by the province layer.
cities = [f for f in prefectures if f['properties']['id'] not in ids and
          f['properties']['地名'].endswith(('市', '州', '盟', '地区'))]
database = {'schema': 1, 'version': VERSION, 'year': 2023,
            'regions': sorted([convert(f, ids) for f in provinces], key=lambda f:f['id']),
            'cities': sorted([convert(f, ids) for f in cities], key=lambda f:f['id'])}
OUT.mkdir(parents=True, exist_ok=True)
output = OUT / 'offline-china-places.json'
output.write_text(json.dumps(database, ensure_ascii=False, separators=(',', ':'))+'\n')
manifest = {'source': 'cn-atlas 0.1.2', 'revision': REVISION, 'dataYear': 2023,
            'url': 'https://github.com/BarbarossaWang/cn-atlas/tree/'+REVISION,
            'sourceLicense': 'ISC (declared in package.json)', 'upstream': 'CTAmap / ruiduobao/shengshixian.com (MIT)',
            'modifications': 'Converted GeoJSON to bounding-box-indexed polygons; coordinates rounded to 5 decimals; excluded directly administered counties from city layer.',
            'regions': len(database['regions']), 'cities': len(database['cities']),
            'bytes': output.stat().st_size, 'sha256': hashlib.sha256(output.read_bytes()).hexdigest(),
            'inputs': {p.name:hashlib.sha256(p.read_bytes()).hexdigest() for p in [SOURCE/'cn-atlas-provinces.json',SOURCE/'cn-atlas-prefectures.json']}}
(SOURCE/'manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({k:manifest[k] for k in ['regions','cities','bytes','sha256']}))
