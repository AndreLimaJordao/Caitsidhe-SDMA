#!/usr/bin/env python3
"""Read-only path, naming and fixture compatibility checks; no external packages."""
from pathlib import Path
import hashlib
import json
import re

root = Path(__file__).resolve().parent.parent
errors = []
checked_paths = set()
for path in root.rglob('*'):
    if not path.is_file() or any(p in {'build', 'reports'} for p in path.relative_to(root).parts):
        continue
    rel = path.relative_to(root).as_posix()
    if re.search(r'(^|[_/])m\d+(?=[_./]|$)', rel, re.I):
        errors.append(f'Milestone filename: {rel}')
    if path.suffix in {'.sh','.tcl','.ps1','.sv','.v','.py','.md','.S','.c','.h'}:
        text = path.read_text(encoding='utf-8-sig')
        for match in re.finditer(r'(?:rtl|tb|legacy|scripts|firmware)/[\w./-]+\.(?:sv|v|f|mem|vh|py|sh|tcl|ps1|c|h)\b', text):
            name = match[0]
            checked_paths.add(name)
            if not (root/name).is_file():
                errors.append(f'{rel}: missing {name}')
        if path.name != 'check_project.py' and path.suffix in {'.sv','.v','.c','.h','.S','.sh','.tcl','.ps1','.py'}:
            if re.search(r'\b(?:m\d+_|tb_m\d+_|sos_|SOS_|sosf_|SOSF_)', text):
                errors.append(f'{rel}: obsolete identifier prefix')
        if path.suffix == '.py':
            compile(text,str(path),'exec')
    if path.suffix == '.f':
        for line in path.read_text(encoding='utf-8').splitlines():
            name = line.strip().removeprefix('-f ').strip()
            if name and not name.startswith('#'):
                checked_paths.add(name)
                if not (root/name).is_file(): errors.append(f'{rel}: missing {name}')

mapping = json.loads((root/'docs/rename_map.json').read_text(encoding='utf-8'))
fixture_count = 0
for row in mapping:
    path = root/row['new']
    if not path.is_file(): errors.append(f'Migration target missing: {row["new"]}')
    if path.suffix == '.mem':
        fixture_count += 1
        actual = hashlib.sha256(path.read_bytes()).hexdigest()
        if actual != row['original_sha256']:
            errors.append(f'Fixture bytes changed: {row["new"]}')

if errors:
    raise SystemExit('\n'.join(errors))
print(f'PASS: {len(mapping)} migration targets and {len(checked_paths)} referenced paths')
print(f'PASS: {fixture_count} memory fixtures byte-identical to the previous project')
print('PASS: functional filenames, identifier prefixes and Python syntax')
