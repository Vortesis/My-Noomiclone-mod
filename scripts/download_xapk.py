import re, json, sys, requests

out = sys.argv[1]
url = "https://trashbox.ru/files30/2786741/com.jameswest.noomiclone_98.xapk/"
headers = {
    "User-Agent": "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"
}
html = requests.get(url, headers=headers, timeout=30).text
m = re.search(r'myfiles_json\s*=\s*(\{.*?\});', html, re.S)
if not m:
    sys.exit("myfiles_json not found")

data = json.loads(m.group(1))
files = []

def walk(obj):
    if isinstance(obj, dict):
        if "file_id" in obj and "key" in obj:
            files.append(obj)
        for v in obj.values():
            walk(v)
    elif isinstance(obj, list):
        for v in obj:
            walk(v)

walk(data)
target = next((f for f in files if f.get("name", "").endswith(".xapk")), None)
if not target:
    sys.exit("No XAPK found")

direct = f"https://trashbox.ru/files20/{target['file_id']}_{target['key']}/{target['name']}"
with requests.get(direct, headers=headers, stream=True, timeout=180) as r:
    r.raise_for_status()
    with open(out, "wb") as f:
        for chunk in r.iter_content(1024 * 1024):
            if chunk:
                f.write(chunk)
