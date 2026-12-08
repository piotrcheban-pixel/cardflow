import json,sys,base64,pathlib
sys.path.insert(0,r"tool")
from stitch_mcp import Mcp
root=pathlib.Path("Redesign/audit/final/home")
data=json.loads((root/"stitch_screens.json").read_text(encoding="utf-8"))
out=root/"stitch_raw"; out.mkdir(exist_ok=True)
m=Mcp(); m.initialize()
for s in data["screens"]:
    name=f'{s["concept"]}_{s["device"]}_{s["state"]}.png'
    r=m.call("download_file",{"name":s["screenshotFile"]})
    obj=json.loads(r["content"][0]["text"])
    (out/name).write_bytes(base64.b64decode(obj["image"]))
    print(name, obj.get("imageMetadata"))
print("raw count", len(list(out.glob("*.png"))))
