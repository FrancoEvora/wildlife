import concurrent.futures, hashlib, json, pathlib, urllib.request
root = pathlib.Path(__file__).resolve().parents[1]
items = json.loads((root / 'Scripts/artwork.json').read_text())
assert len(items) == 52, 'Expected verified illustrations for the exercise catalog'
def download(item):
    data = urllib.request.urlopen(item['url'], timeout=45).read()
    digest = hashlib.sha1(b'blob ' + str(len(data)).encode() + b'\0' + data).hexdigest()
    if digest != item['sha'] or not data.startswith(b'\x89PNG\r\n\x1a\n'):
        raise RuntimeError('Invalid artwork: ' + item['name'])
    folder = root / 'Ritmo/Assets.xcassets' / (item['name'] + '.imageset')
    folder.mkdir(parents=True, exist_ok=True)
    (folder / 'reference.png').write_bytes(data)
    (folder / 'Contents.json').write_text(json.dumps({'images':[{'filename':'reference.png','idiom':'universal'}], 'info':{'author':'xcode','version':1}}))
with concurrent.futures.ThreadPoolExecutor(max_workers=5) as pool:
    list(pool.map(download, items))
print('52 verified, licensed exercise images bundled for offline use.')
