"""Seed only a named, disposable Buckets test simulator before UI checks."""
import datetime
import json
from pathlib import Path
import subprocess
import sys
import uuid

simulator = sys.argv[1]
devices = json.loads(subprocess.check_output(['xcrun', 'simctl', 'list', 'devices', '--json']))
device = next((d for group in devices['devices'].values() for d in group if d['udid'] == simulator), None)
if not device or device['name'] != 'Buckets Refinement Checks':
    raise SystemExit('Refusing to seed anything except the disposable Buckets Refinement Checks simulator.')
subprocess.run(['xcrun', 'simctl', 'terminate', simulator, 'com.buckets.demo'], capture_output=True)
container = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', simulator, 'com.buckets.demo', 'data'], text=True).strip())
outdoors, later = str(uuid.uuid4()).upper(), str(uuid.uuid4()).upper()
now = (datetime.datetime.now(datetime.timezone.utc) - datetime.datetime(2001, 1, 1, tzinfo=datetime.timezone.utc)).total_seconds()
library = {'buckets': [{'id': outdoors, 'name': 'Outdoors', 'symbol': '', 'color': 0}, {'id': later, 'name': 'Read later', 'symbol': '', 'color': 3}], 'links': []}
for index in range(7):
    library['links'].append({'id': str(uuid.uuid4()).upper(), 'title': 'Find your next campsite' if index == 0 else f'Reference {index}', 'url': f'https://example.com/{index}', 'note': 'A place to keep for the weekend' if index == 0 else '', 'tags': '', 'bucketID': outdoors, 'favorite': False, 'createdAt': now - 3600 - index * 100})
documents = container / 'Documents'
documents.mkdir(exist_ok=True)
(documents / 'buckets-library.json').write_text(json.dumps(library))
for filename in ['buckets-trash.json', 'buckets-sync-journal.json']:
    (documents / filename).unlink(missing_ok=True)
subprocess.run(['xcrun', 'simctl', 'spawn', simulator, 'defaults', 'write', 'com.buckets.demo', 'automaticPreviews', '-bool', 'false'], check=True)
print('Seeded two buckets and seven synthetic links; no personal data used.')
