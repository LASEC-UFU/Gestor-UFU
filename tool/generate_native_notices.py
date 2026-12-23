"""Export public module identities and their license texts, excluding local paths."""
import json
import pathlib
import subprocess

root = pathlib.Path(__file__).resolve().parents[1]
module = root / 'native' / 'yggtransport'
raw = subprocess.run(['go', 'list', '-m', '-json', 'all'], cwd=module,
                     check=True, capture_output=True, text=True, encoding='utf-8').stdout
decoder = json.JSONDecoder()
module_graph = {}
while raw.strip():
    item, end = decoder.raw_decode(raw.lstrip())
    raw = raw.lstrip()[end:]
    module_graph[item['Path']] = item
packages = subprocess.run(['go', 'list', '-deps', '-json', '.'], cwd=module,
                         check=True, capture_output=True, text=True, encoding='utf-8').stdout
linked_modules = {'golang.org/x/mobile': module_graph['golang.org/x/mobile']}
while packages.strip():
    item, end = decoder.raw_decode(packages.lstrip())
    packages = packages.lstrip()[end:]
    if 'Module' in item:
        linked_modules[item['Module']['Path']] = item['Module']
records = []
notices = []
missing = []
for item in sorted(linked_modules.values(), key=lambda value: value['Path']):
    record = {k: item[k] for k in ('Path', 'Version', 'Sum', 'GoModSum', 'GoVersion') if k in item}
    records.append(record)
    if item.get('Main'):
        continue
    directory = pathlib.Path(item.get('Dir', ''))
    candidates = sorted(p for p in directory.glob('*') if p.is_file() and
                        p.name.lower().startswith(('license', 'licence', 'copying')))
    if not candidates:
        missing.append(item['Path'])
        continue
    for path in candidates:
        notices.append(f"\n{'=' * 72}\n{item['Path']} {item.get('Version', '')}\n"
                       f"{path.name}\n{'=' * 72}\n{path.read_text(encoding='utf-8', errors='replace')}\n")
(module / 'modules-sbom.json').write_text(json.dumps({'modules': records,
    'scope': 'node.go runtime packages plus Android gomobile runtime; not an SPDX certification',
    'licenseTextsNotFound': missing}, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
(module / 'THIRD-PARTY-NOTICES.txt').write_text('Public upstream license texts; legal review pending.\n' +
                                            ''.join(notices), encoding='utf-8')
print(f'{len(records)} modules; {len(missing)} license text(s) not found in module root')
for asset_root in (root / 'assets' / 'remote_access', root / 'mobile' / 'assets' / 'remote_access'):
    asset_root.mkdir(parents=True, exist_ok=True)
    (asset_root / 'THIRD-PARTY-NOTICES.txt').write_text(
        (module / 'THIRD-PARTY-NOTICES.txt').read_text(encoding='utf-8'), encoding='utf-8')
