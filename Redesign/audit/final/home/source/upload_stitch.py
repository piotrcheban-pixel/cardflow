import json,sys,base64,pathlib,time
sys.path.insert(0,r"tool")
from stitch_mcp import Mcp
root=pathlib.Path("Redesign/audit/final/home")
data=json.loads((root/"stitch_screens.json").read_text(encoding="utf-8"))
m=Mcp(); m.initialize()
done=0; failed=[]
for s in data["screens"]:
    key=f'{s["concept"]}_{s["device"]}_{s["state"]}'
    png=root/"renders"/f"{key}.png"
    html=root/"stitch_html"/f"{key}.html"
    payload={
      "name":f'{data["project"]}/screens/{s["id"]}',
      "screenshotBase64":base64.b64encode(png.read_bytes()).decode(),
      "htmlCodeBase64":base64.b64encode(html.read_bytes()).decode(),
      "updateMask":["html_code","screenshot"],
    }
    for attempt in range(1,4):
        try:
            r=m.call("update_screen",payload)
            done+=1
            print(f"{key} OK", flush=True)
            break
        except Exception as exc:
            print(f"{key} attempt {attempt} failed: {exc}", flush=True)
            if attempt==3:
                failed.append(key)
            time.sleep(2)
print("done",done,"failed",failed)

